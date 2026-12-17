import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:piper_phonemize/piper_phonemize.dart' as piper;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'neural_voice_manifest.dart';

/// One synthesized sentence, written to a temporary WAV file.
class NeuralClip {
  const NeuralClip({required this.path, required this.duration});

  final String path;
  final Duration duration;
}

/// Offline neural voices (Piper) downloaded on first use.
///
/// Models are streamed to disk by [NeuralVoiceStore]; this engine points the
/// sherpa-onnx worker at the downloaded files. Inference runs in a dedicated
/// isolate; only the resulting WAV path is sent back to the UI. Playback uses
/// just_audio so the media session/background playback keep working.
class NeuralTtsEngine {
  NeuralTtsEngine();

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

    // Only include voices that have actually been downloaded.
    final voices = <String, Object>{};
    for (final spec in neuralVoiceManifest) {
      final model = File('$root/${spec.dirName}/${spec.modelFileName}');
      if (!model.existsSync()) continue;
      voices[spec.id] = <String, String>{
        'model': '$root/${spec.dirName}/${spec.modelFileName}',
        'tokens': '$root/${spec.dirName}/${spec.tokensFileName}',
        'voice': spec.piperVoice,
      };
    }
    if (voices.isEmpty) {
      throw StateError(
        'No offline voice downloaded yet. Download one in the voice menu.',
      );
    }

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
        <String, Object>{
          'voices': voices,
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
          duration:
              Duration(milliseconds: (message['durationMs'] as num).toInt()),
        ),
      );
    } else {
      completer.completeError(StateError('${message['error']}'));
    }
  }

  /// Synthesize [text] with the downloaded voice [voiceId].
  Future<NeuralClip> synthesize({
    required String voiceId,
    required String text,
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
      'voiceId': voiceId,
      'text': text,
      'speed': speed,
      'out': out,
    });
    try {
      // First synthesis per voice pays the model-load cost (cold), so give it a
      // generous budget; afterwards synthesis is fast.
      return await completer.future.timeout(const Duration(seconds: 90));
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

  /// Plays raw WAV bytes (used for cloud voice sample playback).
  Future<void> playFileFromBytes(Uint8List bytes) async {
    final outDir = await getTemporaryDirectory();
    final path = '${outDir.path}/readsnview_sample_${DateTime.now().millisecondsSinceEpoch}.wav';
    await File(path).writeAsBytes(bytes);
    try {
      await _player.setFilePath(path);
      await _player.play();
    } finally {
      try { await File(path).delete(); } catch (_) {}
    }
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

/// Background worker: owns the sherpa-onnx (Piper) VITS engines.
@pragma('vm:entry-point')
void _neuralWorkerMain(List<Object?> args) {
  final mainSend = args[0] as SendPort;
  final config = (args[1] as Map).cast<String, Object>();
  final voices = (config['voices'] as Map).cast<String, Object>();
  final receive = ReceivePort();
  mainSend.send(receive.sendPort);

  final engines = <String, sherpa.OfflineTts>{};

  sherpa.OfflineTts ttsFor(String voiceId) {
    return engines.putIfAbsent(
      voiceId,
      () {
        final fileMap =
            (voices[voiceId] as Map).cast<String, String>();
        return sherpa.OfflineTts(
          sherpa.OfflineTtsConfig(
            model: sherpa.OfflineTtsModelConfig(
              vits: sherpa.OfflineTtsVitsModelConfig(
                model: fileMap['model']!,
                tokens: fileMap['tokens']!,
              ),
              numThreads: 2,
            ),
            maxNumSentences: 1,
          ),
        );
      },
    );
  }

  try {
    sherpa.initBindings();
    piper.initBindings();
    final sampleRate =
        piper.PiperPhonemize.initialize('${config['espeakDir']}');
    if (sampleRate < 0) {
      throw StateError('espeak-ng initialization failed');
    }
    mainSend.send(<String, Object>{'cmd': 'ready'});
  } catch (error) {
    mainSend.send(<String, Object>{'cmd': 'fatal', 'error': '$error'});
    return;
  }

  receive.listen((Object? message) {
    if (message is! Map) return;
    if (message['cmd'] == 'dispose') {
      for (final tts in engines.values) {
        tts.free();
      }
      engines.clear();
      receive.close();
      return;
    }
    if (message['cmd'] != 'synth') return;

    final id = message['id'];
    final out = '${message['out']}';
    try {
      final voiceId = '${message['voiceId']}';
      final text = '${message['text']}';
      final speed = (message['speed'] as num?)?.toDouble() ?? 1.0;

      final fileMap = (voices[voiceId] as Map? ?? const <String, String>{})
          .cast<String, String>();
      final piperVoice = fileMap['voice'] ?? 'en-us';

      final sentences = piper.PiperPhonemize.phonemize(
        text,
        voice: piperVoice,
      ).where((sentence) => sentence.isNotEmpty).toList();
      if (sentences.isEmpty) {
        throw StateError('No phonemes produced for "$text"');
      }

      final tts = ttsFor(voiceId);
      final audio = tts.generateWithConfig(
        text: '',
        config: sherpa.OfflineTtsGenerationConfig(
          sid: 0,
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