import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:piper_phonemize/piper_phonemize.dart' as piper;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// One synthesized sentence, written to a temporary WAV file.
class NeuralClip {
  const NeuralClip({required this.path, required this.duration});

  final String path;
  final Duration duration;
}

/// Bundled offline neural voices.
///
/// Kokoro (English, int8) and Piper (Tamil) run through sherpa-onnx. Model
/// inference blocks, so it happens in a dedicated isolate; only the resulting
/// WAV path is sent back to the UI. Playback uses just_audio so the existing
/// media session and background playback keep working.
class NeuralTtsEngine {
  NeuralTtsEngine();

  static const _modelVersion = 'tts-v1';
  static const _kokoroModel = 'model.int8.onnx';
  static const _taModel = 'ta_IN-rasa_female-medium.onnx';

  final AudioPlayer _player = AudioPlayer();

  Isolate? _isolate;
  SendPort? _toWorker;
  ReceivePort? _fromWorker;
  Completer<void>? _readyCompleter;
  Future<void>? _readyFuture;
  final Map<int, Completer<NeuralClip>> _pending = {};
  int _nextRequestId = 1;
  String? _espeakDir;
  String? _outDir;
  bool _disposed = false;

  String? _lastError;
  String? get lastError => _lastError;
  bool get isReady => _toWorker != null && _readyCompleter == null;

  /// Copies the bundled weights on first run and starts the worker isolate.
  Future<void> ensureReady() {
    if (_disposed) {
      return Future.error(StateError('NeuralTtsEngine was disposed'));
    }
    return _readyFuture ??= _prepare().catchError((Object error) {
      _lastError = '$error';
      _readyFuture = null;
      throw error;
    });
  }

  Future<void> _prepare() async {
    final support = await getApplicationSupportDirectory();
    final root = '${support.path}/tts_models';
    await _copyBundledModels(root);
    _espeakDir = await piper.extractEspeakNgData();
    _outDir = (await getTemporaryDirectory()).path;

    final receive = ReceivePort();
    _fromWorker = receive;
    receive.listen(_onWorkerMessage);

    final ready = Completer<void>();
    _readyCompleter = ready;

    _isolate = await Isolate.spawn<List<Object?>>(
      _neuralWorkerMain,
      <Object?>[
        receive.sendPort,
        <String, String>{
          'kokoroModel': '$root/kokoro/$_kokoroModel',
          'kokoroVoices': '$root/kokoro/voices.bin',
          'kokoroTokens': '$root/kokoro/tokens.txt',
          'taModel': '$root/ta/$_taModel',
          'taTokens': '$root/ta/tokens.txt',
          'espeakDir': _espeakDir!,
        },
      ],
      errorsAreFatal: true,
      onError: receive.sendPort,
      onExit: receive.sendPort,
    );

    try {
      await ready.future.timeout(const Duration(seconds: 90));
    } catch (error) {
      _lastError = '$error';
      _readyCompleter = null;
      rethrow;
    }
    _readyCompleter = null;
  }

  Future<void> _copyBundledModels(String root) async {
    final marker = File('$root/.$_modelVersion');
    final kokoroModel = File('$root/kokoro/$_kokoroModel');
    final taModel = File('$root/ta/$_taModel');
    if (await marker.exists() &&
        await kokoroModel.exists() &&
        await taModel.exists()) {
      return;
    }

    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final keys = manifest
        .listAssets()
        .where((key) => key.startsWith('assets/tts/'))
        .toList(growable: false);
    for (final key in keys) {
      final relative = key.substring('assets/tts/'.length);
      final target = File('$root/$relative');
      if (await target.exists() && await target.length() > 0) continue;
      await target.parent.create(recursive: true);
      final data = await rootBundle.load(key);
      final bytes =
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final temp = File('${target.path}.part');
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(target.path);
    }
    await marker.writeAsString(_modelVersion, flush: true);
  }

  void _onWorkerMessage(Object? message) {
    if (message is SendPort) {
      _toWorker = message;
      return;
    }
    if (message is List) {
      // Isolate error/exit notifications arrive as [error, stackTrace].
      final text = message.isEmpty ? 'worker failed' : '${message.first}';
      _lastError = text;
      final pendingReady = _readyCompleter;
      if (pendingReady != null && !pendingReady.isCompleted) {
        pendingReady.completeError(StateError(text));
      }
      for (final entry in _pending.values) {
        if (!entry.isCompleted) entry.completeError(StateError(text));
      }
      _pending.clear();
      return;
    }
    if (message is! Map) return;
    final cmd = message['cmd'];
    if (cmd == 'ready') {
      final pendingReady = _readyCompleter;
      if (pendingReady != null && !pendingReady.isCompleted) {
        pendingReady.complete();
      }
      return;
    }
    if (cmd == 'fatal') {
      _lastError = '${message['error']}';
      final pendingReady = _readyCompleter;
      if (pendingReady != null && !pendingReady.isCompleted) {
        pendingReady.completeError(StateError(_lastError!));
      }
      return;
    }
    final id = message['id'];
    if (id is! int) return;
    final completer = _pending.remove(id);
    if (completer == null || completer.isCompleted) return;
    if (message['ok'] == true) {
      completer.complete(
        NeuralClip(
          path: '${message['path']}',
          duration: Duration(milliseconds: (message['durationMs'] as num).toInt()),
        ),
      );
    } else {
      completer.completeError(StateError('${message['error']}'));
    }
  }

  /// Synthesize [text] into a temporary WAV file. [language] is 'en' or 'ta'.
  Future<NeuralClip> synthesize({
    required String text,
    required String language,
    int sid = 0,
    double speed = 1.0,
  }) async {
    await ensureReady();
    final toWorker = _toWorker;
    if (toWorker == null) {
      throw StateError('Neural voice worker is not running');
    }
    final id = _nextRequestId++;
    final completer = Completer<NeuralClip>();
    _pending[id] = completer;
    final out = '$_outDir/neural_$id.wav';
    toWorker.send(<String, Object>{
      'cmd': 'synth',
      'id': id,
      'text': text,
      'lang': language,
      'sid': sid,
      'speed': speed,
      'out': out,
    });
    try {
      // First synthesis per language pays the model-load cost (cold), so give
      // it a generous budget; afterwards synthesis is fast.
      return await completer.future
          .timeout(const Duration(seconds: 90));
    } on TimeoutException {
      _pending.remove(id);
      _lastError ??= 'Offline voice timed out (no audio produced)';
      throw StateError(_lastError!);
    }
  }

  /// Loads and plays [clip]. The returned future completes when playback
  /// finishes, is paused, or is stopped.
  Future<void> playClip(NeuralClip clip) async {
    await _player.setFilePath(clip.path);
    await _player.play();
  }

  /// Plays an arbitrary audio file (used for cloud TTS playback).
  Future<void> playFile(String path) async {
    await _player.setFilePath(path);
    await _player.play();
  }

  Future<void> pause() async {
    try {
      await _player.pause();
    } catch (error) {
      debugPrint('NeuralTtsEngine pause failed: $error');
    }
  }

  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (error) {
      debugPrint('NeuralTtsEngine stop failed: $error');
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _fromWorker?.close();
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _fromWorker = null;
    _toWorker = null;
    await _player.dispose();
  }
}

/// Background worker: owns the sherpa-onnx engines and piper-phonemize.
@pragma('vm:entry-point')
void _neuralWorkerMain(List<Object?> args) {
  final mainSend = args[0] as SendPort;
  final config = (args[1] as Map).cast<String, String>();
  final receive = ReceivePort();
  mainSend.send(receive.sendPort);

  sherpa.OfflineTts? enTts;
  sherpa.OfflineTts? taTts;

  sherpa.OfflineTts ttsFor(String language) {
    if (language == 'ta') {
      return taTts ??= sherpa.OfflineTts(
        sherpa.OfflineTtsConfig(
          model: sherpa.OfflineTtsModelConfig(
            vits: sherpa.OfflineTtsVitsModelConfig(
              model: config['taModel']!,
              tokens: config['taTokens']!,
            ),
            numThreads: 2,
          ),
          maxNumSentences: 1,
        ),
      );
    }
    return enTts ??= sherpa.OfflineTts(
      sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          kokoro: sherpa.OfflineTtsKokoroModelConfig(
            model: config['kokoroModel']!,
            voices: config['kokoroVoices']!,
            tokens: config['kokoroTokens']!,
          ),
          numThreads: 2,
        ),
        maxNumSentences: 1,
      ),
    );
  }

  try {
    sherpa.initBindings();
    piper.initBindings();
    final sampleRate =
        piper.PiperPhonemize.initialize(config['espeakDir']!);
    if (sampleRate < 0) {
      throw StateError('espeak-ng initialization failed');
    }
    // Engines are loaded lazily per language on first synthesis (see
    // [ttsFor]); loading both up front doubles peak model memory and can
    // OOM the process on phones.
    mainSend.send(<String, Object>{'cmd': 'ready'});
  } catch (error) {
    mainSend.send(<String, Object>{'cmd': 'fatal', 'error': '$error'});
    return;
  }

  receive.listen((Object? message) {
    if (message is! Map) return;
    if (message['cmd'] == 'dispose') {
      enTts?.free();
      taTts?.free();
      receive.close();
      return;
    }
    if (message['cmd'] != 'synth') return;

    final id = message['id'];
    final out = '${message['out']}';
    try {
      final language = '${message['lang']}';
      final text = '${message['text']}';
      final sid = (message['sid'] as num?)?.toInt() ?? 0;
      final speed = (message['speed'] as num?)?.toDouble() ?? 1.0;

      final sentences = piper.PiperPhonemize.phonemize(
        text,
        voice: language == 'ta' ? 'ta' : 'en-us',
      ).where((sentence) => sentence.isNotEmpty).toList();
      if (sentences.isEmpty) {
        throw StateError('No phonemes produced for "$text"');
      }

      final tts = ttsFor(language);
      final audio = tts.generateWithConfig(
        text: '',
        config: sherpa.OfflineTtsGenerationConfig(
          sid: sid,
          speed: speed,
          phonemeCodepoints: sentences,
        ),
      );
      if (audio.samples.isEmpty || audio.sampleRate <= 0) {
        throw StateError('Model produced no audio');
      }
      final ok = sherpa.writeWave(
        filename: out,
        samples: audio.samples,
        sampleRate: audio.sampleRate,
      );
      if (!ok) throw StateError('Could not write $out');
      final durationMs =
          (audio.samples.length * 1000 / audio.sampleRate).round();
      mainSend.send(<String, Object>{
        'id': id is int ? id : -1,
        'ok': true,
        'path': out,
        'durationMs': durationMs,
      });
    } catch (error) {
      mainSend.send(<String, Object>{
        'id': id is int ? id : -1,
        'ok': false,
        'error': '$error',
      });
    }
  });
}
