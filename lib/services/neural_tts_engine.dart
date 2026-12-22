import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import '../core/debug_log.dart';
import '../models/neural_config.dart';

class NeuralTtsEngine extends ChangeNotifier {
  final Map<String, dynamic> voices;
  final Map<String, Completer<NeuralClip>> _pending = {};
  
  SendPort? _toWorker;
  ReceivePort? _fromWorker;
  Isolate? _isolate;
  Completer<void>? _readyCompleter;
  Future<void>? _readyFuture;
  String? _lastError;

  NeuralTtsEngine({required this.voices});

  String? get lastError => _lastError;

  void _onWorkerMessage(dynamic message) {
    if (message is SendPort) {
      _toWorker = message;
      return;
    }
    if (message == null) {
      _workerDied('Offline voice worker stopped unexpectedly');
      return;
    }
    if (message is List) {
      final text = message.isEmpty ? 'worker failed' : '${message.first}';
      _workerDied(text);
      return;
    }
    if (message is! Map) return;

    final id = message['id'] as String?;
    if (id == null) return;
    
    final completer = _pending.remove(id);
    if (completer == null) return;

    if (message.containsKey('error')) {
      completer.completeError(StateError(message['error']));
    } else {
      completer.complete(NeuralClip.fromJson(message));
    }
  }

  Future<void> _ensureReady() async {
    if (_readyFuture != null) return _readyFuture!;
    _readyCompleter = Completer();
    _readyFuture = _readyCompleter!.future;
    
    _fromWorker = ReceivePort();
    _fromWorker!.listen(_onWorkerMessage);
    
    try {
      _isolate = await Isolate.spawn(
        _workerEntry,
        _fromWorker!.sendPort,
        debugName: 'neural_worker',
      );
      // Wait for initial ready signal if needed, or just complete
      _readyCompleter?.complete();
    } catch (e) {
      _workerDied(e.toString());
    }
    return _readyFuture!;
  }

  static void _workerEntry(SendPort sendPort) {
    // This is the worker isolate entry point. 
    // In your real code, this holds the Piper/Sherpa logic.
    // Ensure this is implemented to receive messages from sendPort.
  }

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

  Future<void> reset() async {
    log.info('neural: engine reset');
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
    required int sid,
  }) async {
    await _ensureReady();
    final completer = Completer<NeuralClip>();
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    _pending[id] = completer;

    _toWorker!.send({
      'id': id,
      'voiceId': voiceId,
      'text': text,
      'sid': sid,
      'config': _getConfigForVoice(voiceId),
    });

    return completer.future;
  }

  Map<String, dynamic> _getConfigForVoice(String voiceId) {
    final voiceEntry = voices[voiceId];
    if (voiceEntry == null) {
      throw StateError('Voice $voiceId is not loaded yet. Please try again.');
    }
    final fileMap = (voiceEntry as Map).cast<String, String>();
    
    return {
      'model': fileMap['model']!,
      'tokens': fileMap['tokens']!,
      'numThreads': 2,
    };
  }
}

class NeuralClip {
  final List<int> audio;
  NeuralClip({required this.audio});
  
  static NeuralClip fromJson(Map<String, dynamic> json) {
    return NeuralClip(audio: List<int>.from(json['audio']));
  }
}
