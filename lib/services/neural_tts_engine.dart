import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:piper_phonemize/piper_phonemize.dart' as piper;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../core/debug_log.dart';
import 'neural_voice_manifest.dart';

class NeuralClip {
  const NeuralClip({required this.path, required this.duration});

  final String path;
  final Duration duration;
}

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

    final voices = <String, Object>{};
    for (final spec in neuralVoiceManifest) {
      final model = File('$root/${spec.dirName}/${spec.modelFileName}');
      if (!model.existsSync()) continue;
      final size = model.lengthSync();
      voices[spec.id] = <String, String>{
        'model': '$root/${spec.dirName}/${spec.modelFileName}',
        'tokens': '$root/${spec.dirName}/${spec.tokensFileName}',
        'voice': spec.piperVoice,
      };
      log.info('neural voice: ${spec.id} model=${size}B piper=${spec.piperVoice}');
    }
    if (voices.isEmpty) {
      throw StateError(
        'No offline voice downloaded yet. Download one in the voice menu.',
      );
    }

    log.info('neural: extracting espeak-ng data...');
    _espeakDir = await piper.extractEspeakNgData();
    log.info('neural: espeak dir=$_espeakDir');
    _outDir = (await getTemporaryDirectory()).path;

    final receive = ReceivePort();
    _fromWorker = receive;
    receive.listen(_onWorkerMessage);

    final ready = Completer<void>();
    _readyCompleter = ready;

    log.info('neural: spawning worker isolate...');
    final logFilePath = await log.filePath;
    _isolate = await Isolate.spawn<List<Object?>>(
      _neuralWorkerMain,
      <Object?>[
        receive.sendPort,
        <String, Object>{
          'voices': voices,
          'espeakDir': _espeakDir!,
          'logPath': logFilePath,
        },
      ],
      errorsAreFatal: true,
      onError: receive.sendPort,
      onExit: receive.sendPort,
    );

    log.info('neural: worker isolate spawned, waiting ready...');
    try {
      await ready.future.timeout(const Duration(seconds: 90));
      log.info('neural: worker ready');
    } catch (error) {
      _lastError = '$error';
      _readyFuture = null;
      log.error('neural: worker ready timeout/fail: $error');
      rethrow;
    }
    _readyCompleter = null;
  }

  void _onWorkerMessage(Object? message) {
    if (message is SendPort) {
      _toWorker = message;
      return;
    }
    if (message == null) {
      // onExit: the worker isolate is gone.
      _workerDied('Offline voice worker stopped unexpectedly');
      return;
    }
    if (message is List) {
      final text = message.isEmpty ? 'worker failed' : '${message.first}';
      _workerDied(text);
      return;
    }
    if (message is! Map) return;
    final cmd = message['cmd'];

    // Worker debug messages — log them immediately.
    if (cmd == 'dbg') {
      final m = '${message['msg']}';
      final level = '${message['level'] ?? 'I'}';
      if (level == 'E') {
        log.error('neural/worker: $m');
      } else {
        log.info('neural/worker: $m');
      }
      return;
    }

    if (cmd == 'ready') {
      final pendingReady = _readyCompleter;
      if (pendingReady != null && !pendingReady.isCompleted) {
        pendingReady.complete();
      }
      return;
    }
    if (cmd == 'fatal') {
      _lastError = '${message['error']}';
      log.error('neural/worker fatal: $_lastError');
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
      log.error('neural/worker synth error: ${message['error']}');
      completer.completeError(StateError('${message['error']}'));
    }
  }

  /// The worker is dead: forget it so the next request starts a fresh one
  /// instead of sending messages to a port nobody listens to (which used to
  /// time out after 90 s, every time, until the app was restarted).
  void _workerDied(String text) {
    _lastError = text;
    log.error('neural: worker error/exit: $text');
    final pendingReady = _readyCompleter;
    if (pendingReady != null && !pendingReady.isCompleted) {
      pendingReady.completeError(StateError(text));
    }
    for (final entry in _pending.values) {
      if (!entry.isCompleted) entry.completeError(StateError(text));
    }
    _pending.clear();
    _fromWorker?.close();
    _fromWorker = null;
    _isolate = null;
    _toWorker = null;
    _readyCompleter = null;
    _readyFuture = null;
  }

  /// Stops the worker so the next synth re-reads which voices are downloaded.
  /// Call after downloading or deleting a voice.
  Future<void> reset() async {
    _isolate?.kill(priority: Isolate.immediate);
    _fromWorker?.close();
    for (final entry in _pending.values) {
      if (!entry.isCompleted) {
        entry.completeError(StateError('Offline voice engine was reset'));
      }
    }
    _pending.clear();
    _isolate = null;
    _fromWorker = null;
    _toWorker = null;
    _readyCompleter = null;
    _readyFuture = null;
  }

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
    log.info('neural: synth id=$id voice=$voiceId textLen=${text.length} speed=$speed');
    toWorker.send(<String, Object>{
      'cmd': 'synth',
      'id': id,
      'voiceId': voiceId,
      'text': text,
      'speed': speed,
      'out': out,
    });
    try {
      final clip = await completer.future.timeout(const Duration(seconds: 90));
      log.info('neural: synth done id=$id durMs=${clip.duration.inMilliseconds}');
      return clip;
    } on TimeoutException {
      _pending.remove(id);
      _lastError ??= 'Offline voice timed out (no audio produced)';
      log.error('neural: synth timeout id=$id');
      throw StateError(_lastError!);
    }
  }

  Future<void> playClip(NeuralClip clip) async {
    await _playAndWait(clip.path);
  }

  Future<void> playFile(String path) async {
    await _playAndWait(path);
  }

  Future<void> playFileFromBytes(Uint8List bytes) async {
    final outDir = await getTemporaryDirectory();
    final path = '${outDir.path}/readsnview_sample_${DateTime.now().millisecondsSinceEpoch}.wav';
    await File(path).writeAsBytes(bytes);
    try {
      await _playAndWait(path);
    } finally {
      try { await File(path).delete(); } catch (_) {}
    }
  }

  /// Plays a file and completes only when the player finishes or is stopped.
  Future<void> _playAndWait(String path) async {
    log.info('neural: playAndWait path=$path');
    await _player.setFilePath(path);
    await _player.play();

    final completer = Completer<void>();
    final startedAt = DateTime.now();
    StreamSubscription? sub;
    sub = _player.playerStateStream.listen((state) {
      // Also complete on idle: after stop() the player transitions to idle
      // and never emits completed, which would otherwise hang this wait
      // (and the playback loop holding the play lock) forever. But ignore
      // idle for the first 500ms: right after play() the player may still
      // report idle before loading, and completing then would advance
      // the loop early and garble chunk order.
      final isIdleLate = state.processingState == ProcessingState.idle &&
          DateTime.now().difference(startedAt) >
              const Duration(milliseconds: 500);
      if (state.processingState == ProcessingState.completed || isIdleLate) {
        sub?.cancel();
        if (!completer.isCompleted) completer.complete();
      }
    });
    if (_player.processingState == ProcessingState.completed) {
      completer.complete();
    }
    try {
      await completer.future.timeout(
        const Duration(seconds: 120),
        onTimeout: () =>
            log.error('neural: playAndWait timed out after 120s'),
      );
    } finally {
      await sub.cancel();
    }
    log.info('neural: playback completed');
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

/// Writes a debug line from the worker isolate directly to the shared
/// log file *synchronously*, so the line survives even if a native call
/// crashes the process right after.
@pragma('vm:entry-point')
void _workerLog(String? logPath, String level, String msg) {
  final ts = DateTime.now().toIso8601String();
  final line = '$ts [$level] neural/worker: $msg\n';
  if (logPath != null) {
    try {
      File(logPath).writeAsStringSync(line, mode: FileMode.append);
    } catch (_) {}
  }
}

@pragma('vm:entry-point')
void _neuralWorkerMain(List<Object?> args) {
  final mainSend = args[0] as SendPort;
  final config = (args[1] as Map).cast<String, Object>();
  final voices = (config['voices'] as Map).cast<String, Object>();
  final logPath = '${config['logPath']}';
  final receive = ReceivePort();
  mainSend.send(receive.sendPort);

  void lg(String level, String msg) => _workerLog(logPath, level, msg);

  final engines = <String, sherpa.OfflineTts>{};

  sherpa.OfflineTts ttsFor(String voiceId) {
    return engines.putIfAbsent(
      voiceId,
      () {
        final voiceEntry = voices[voiceId];
        if (voiceEntry == null) {
          throw StateError(
              'Voice $voiceId is not loaded yet. Please try again.');
        }
        final fileMap = (voiceEntry as Map).cast<String, String>();
        lg('I', 'loading model: ${fileMap['model']}');
        final modelFile = File(fileMap['model']!);
        lg('I', 'model file size: ${modelFile.existsSync() ? modelFile.lengthSync() : 'MISSING'} B');
        final tokensFile = File(fileMap['tokens']!);
        lg('I', 'tokens file size: ${tokensFile.existsSync() ? tokensFile.lengthSync() : 'MISSING'} B');

        lg('I', 'creating sherpa OfflineTts VITS...');
        final tts = sherpa.OfflineTts(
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
        lg('I', 'OfflineTts created OK');
        return tts;
      },
    );
  }

  try {
    lg('I', 'initBindings: sherpa...');
    sherpa.initBindings();
    lg('I', 'initBindings: piper...');
    piper.initBindings();
    lg('I', 'piper_phonemize initialize: ${config['espeakDir']}');
    final sampleRate =
        piper.PiperPhonemize.initialize('${config['espeakDir']}');
    lg('I', 'espeak-ng sampleRate=$sampleRate');
    if (sampleRate < 0) {
      throw StateError('espeak-ng initialization failed');
    }
    mainSend.send(<String, Object>{'cmd': 'ready'});
  } catch (error, stack) {
    lg('E', 'FATAL init: $error\n$stack');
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

      lg('I',
          'synth id=$id voice=$voiceId piperVoice=$piperVoice textLen=${text.length}');

      lg('I',
          'phonemize start: text="${text.length > 40 ? '${text.substring(0, 40)}...' : text}"');
      final sentences = piper.PiperPhonemize.phonemize(
        text,
        voice: piperVoice,
      ).where((sentence) => sentence.isNotEmpty).toList();
      lg('I',
          'phonemize done: ${sentences.length} phoneme sequences');

      if (sentences.isEmpty) {
        throw StateError('No phonemes produced for "$text"');
      }

      lg('I', 'ttsFor creating/loading model...');
      final tts = ttsFor(voiceId);

      lg('I', 'generateWithConfig start...');
      final audio = tts.generateWithConfig(
        text: '',
        config: sherpa.OfflineTtsGenerationConfig(
          sid: 0,
          speed: speed,
          phonemeCodepoints: sentences,
        ),
      );
      lg('I',
          'generateWithConfig done: ${audio.samples.length} samples @ ${audio.sampleRate}Hz');

      if (audio.samples.isEmpty || audio.sampleRate <= 0) {
        throw StateError('Model produced no audio');
      }

      lg('I', 'writeWave to $out');
      final ok = sherpa.writeWave(
        filename: out,
        samples: audio.samples,
        sampleRate: audio.sampleRate,
      );
      if (!ok) throw StateError('Could not write $out');
      final durationMs =
          (audio.samples.length * 1000 / audio.sampleRate).round();
      lg('I', 'synth complete durMs=$durationMs');

      mainSend.send(<String, Object>{
        'id': id is int ? id : -1,
        'ok': true,
        'path': out,
        'durationMs': durationMs,
      });
    } catch (error, stack) {
      lg('E', 'synth error: $error\n$stack');
      mainSend.send(<String, Object>{
        'id': id is int ? id : -1,
        'ok': false,
        'error': '$error',
      });
    }
  });
}
