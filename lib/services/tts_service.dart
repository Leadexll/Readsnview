import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../core/debug_log.dart';
import '../models/word_token.dart';
import 'audio_handler.dart';
import 'chunk_builder.dart';
import 'language_names.dart';
import 'neural_tts_engine.dart';
import 'neural_voice_store.dart';

enum TtsState { stopped, playing, paused }

/// Plays a word-token stream through either the bundled offline neural voices
/// (English / Tamil) or the system flutter_tts engine.
///
/// Neural voices are synthesized sentence-by-sentence in a worker isolate
/// (see [NeuralTtsEngine]) and played back with just_audio, so diagnostics and
/// the media session behave exactly like the system path.
class TtsService extends ChangeNotifier {
  TtsService({
    required this.audioHandler,
    NeuralTtsEngine? neural,
    NeuralVoiceStore? voiceStore,
  })  : _neural = neural ?? NeuralTtsEngine(),
        _voiceStore = voiceStore ?? NeuralVoiceStore();

  final ReadsnViewAudioHandler audioHandler;
  final NeuralTtsEngine _neural;
  final NeuralVoiceStore _voiceStore;
  final FlutterTts _tts = FlutterTts();

  TtsState _state = TtsState.stopped;
  TtsState get state => _state;

  double _uiSpeed = 1.0;
  double get speed => _uiSpeed;

  List<WordToken> _words = const [];
  int _currentWordIndex = 0;
  int get currentWordIndex => _currentWordIndex;

  WordToken? get currentWord =>
      (_currentWordIndex >= 0 && _currentWordIndex < _words.length)
          ? _words[_currentWordIndex]
          : null;

  String _bookTitle = '';
  String _neuralLanguage = '';
  int _neuralSid = 12;
  String _neuralVoiceId = 'en-us-joe';
  bool preparing = false;
  bool get isNeuralConfigured =>
      _neuralLanguage == 'en' || _neuralLanguage == 'ta';
  String? get neuralError => _neural.lastError;

  /// Restart the offline engine so newly downloaded voices are picked up.
  Future<void> resetNeural() => _neural.reset();

  static int neuralSidForVoiceId(String voiceId) {
    switch (voiceId) {
      case 'ta-in-rasa':
        return 0;
      case 'en-gb-northern-male':
        return 9;
      case 'en-us-amy':
        return 10;
      case 'en-us-lessac':
        return 11;
      case 'en-us-joe':
        return 12;
      case 'en-gb-alba':
        return 13;
      case 'en-gb-cori':
        return 14;
      case 'en-gb-alan':
        return 15;
      default:
        return 12; // Joe: bundled default voice
    }
  }

  static String neuralVoiceIdFor(String languageCode, int sid) {
    final code = languageSubtag(languageCode);
    if (code == 'ta') return 'ta-in-rasa';
    if (code != 'en') return '';
    switch (sid) {
      case 9:
        return 'en-gb-northern-male';
      case 10:
        return 'en-us-amy';
      case 11:
        return 'en-us-lessac';
      case 13:
        return 'en-gb-alba';
      case 14:
        return 'en-gb-cori';
      case 15:
        return 'en-gb-alan';
      default:
        return 'en-us-joe';
    }
  }

  String get neuralVoiceId => _neuralVoiceId;

  /// Human-readable reason the last chosen engine failed (then
  /// fell back to the system voice). Consumed by the reader to show a message.
  String? _engineWarning;
  String? get engineWarning => _engineWarning;

  bool _hasWordProgress = false;
  Timer? _fallbackTimer;
  int _session = 0;

  // Callbacks for the reader.
  void Function(int wordIndex)? onWordChanged;
  void Function()? onFinished;

  /// Fired on any TTS platform error so the reader can show a SnackBar.
  void Function(String message)? onPlaybackError;

  /// Applies the user's pronunciation dictionary to an utterance before it is
  /// sent to any TTS engine. Set by the reader from SettingsController.
  String Function(String utterance)? applyPronunciation;

  /// Returns [text] with the pronunciation dictionary applied (no-op when no
  /// override is installed).
  String _pronounced(String text) {
    final fn = applyPronunciation;
    if (fn == null) return text;
    try {
      return fn(text);
    } catch (_) {
      return text;
    }
  }

  void _emitPlaybackError(String message) {
    _engineWarning = message;
    onPlaybackError?.call(message);
  }

  Future<void> init() async {
    await log.event('tts', 'init start');
    try {
      await _tts.awaitSpeakCompletion(true);
    } catch (e) {
      await log.error('tts awaitSpeakCompletion failed: $e');
      _emitPlaybackError('awaitSpeakCompletion failed: $e');
    }
    try {
      await _tts.setSpeechRate(0.5);
    } catch (e) {
      await log.error('tts setSpeechRate failed: $e');
      _emitPlaybackError('setSpeechRate failed: $e');
    }
    try {
      await _tts.setPitch(1.0);
    } catch (e) {
      await log.error('tts setPitch failed: $e');
      _emitPlaybackError('setPitch failed: $e');
    }

    _tts.setStartHandler(() {
      if (_state != TtsState.paused) _setState(TtsState.playing);
    });
    _tts.setCompletionHandler(() {});
    _tts.setCancelHandler(() {});
    _tts.setPauseHandler(() {
      _fallbackTimer?.cancel();
      _setState(TtsState.paused);
    });
    _tts.setContinueHandler(() {
      _setState(TtsState.playing);
    });
    _tts.setErrorHandler((msg) {
      _fallbackTimer?.cancel();
      _emitPlaybackError('System TTS error: $msg');
      if (_state == TtsState.playing) _setState(TtsState.stopped);
    });

    // Word progress callback (Android). Offsets refer to the utterance string.
    _tts.setProgressHandler((String text, int start, int end, String word) {
      _hasWordProgress = true;
      _onTtsProgress(start, end, word);
    });

    audioHandler.onPlay = play;
    audioHandler.onPause = pause;
    audioHandler.onStop = stop;
    audioHandler.onNext = nextSentence;
    audioHandler.onPrevious = previousSentence;
  }

  void load({
    required List<WordToken> words,
    required int startWordIndex,
    required String bookTitle,
  }) {
    _words = words;
    _currentWordIndex =
        startWordIndex.clamp(0, words.isEmpty ? 0 : words.length - 1);
    _bookTitle = bookTitle;
    _hasWordProgress = false;
    _currentUtterance = '';
    notifyListeners();
  }

  Future<void> setSpeed(double uiSpeed) async {
    _uiSpeed = uiSpeed.clamp(0.5, 2.0);
    try {
      await _tts.setSpeechRate((_uiSpeed / 2.0).clamp(0.1, 1.0));
    } catch (e) {
      _emitPlaybackError('setSpeechRate failed: $e');
    }
    notifyListeners();
  }

  /// Restarts playback from the current word at the current speed.
  /// Audio already synthesized/spoken keeps the old speed, so changing
  /// speed mid-playback only takes effect from the next chunk unless the
  /// current chunk is restarted — the speed slider calls this on release.
  Future<void> restartPlayback() async {
    if (_state != TtsState.playing) return;
    await jumpToWord(_currentWordIndex);
  }

  Future<List<dynamic>> getVoices() async {
    try {
      final voices = await _tts.getVoices;
      return (voices as List?) ?? const [];
    } catch (e) {
      _emitPlaybackError('getVoices failed: $e');
      return const [];
    }
  }

  Future<List<dynamic>> getLanguages() async {
    try {
      final languages = await _tts.getLanguages;
      return (languages as List?) ?? const [];
    } catch (e) {
      _emitPlaybackError('getLanguages failed: $e');
      return const [];
    }
  }

  Future<void> setVoice(Map<String, String> voice) async {
    try {
      await _tts.setVoice(voice);
    } catch (e) {
      _emitPlaybackError('setVoice failed: $e');
    }
  }

  Future<void> setLanguage(String locale) async {
    final tag = locale.trim().replaceAll('_', '-');
    if (tag.isEmpty) return;
    try {
      await _tts.setLanguage(tag);
    } catch (e) {
      _emitPlaybackError('setLanguage failed: $e');
    }
  }

  /// Enables the offline neural voice for [languageCode] ('en'/'ta').
  ///
  /// [sid] selects the English model: 6 = US male (ryan), 9 = UK male
  /// (northern_english_male). Tamil always uses sid 0 (rasa). Languages without
  /// an offline voice fall back to the system engine.
  void configureNeural({required String languageCode, required int sid}) {
    final code = languageSubtag(languageCode);
    if (code != 'en' && code != 'ta') {
      _neuralLanguage = '';
      _neuralVoiceId = '';
      notifyListeners();
      return;
    }
    final normalizedSid = code == 'en' ? sid : 0;
    final voiceId = neuralVoiceIdFor(code, normalizedSid);
    if (_neuralLanguage == code &&
        _neuralSid == normalizedSid &&
        _neuralVoiceId == voiceId) {
      return;
    }
    _neuralLanguage = code;
    _neuralSid = normalizedSid;
    _neuralVoiceId = voiceId;
    notifyListeners();
  }

  void disableNeural() {
    if (_neuralLanguage.isEmpty) return;
    _neuralLanguage = '';
    _neuralVoiceId = '';
    notifyListeners();
  }

  /// Kicks off model warm-up in the background (if the voice is downloaded).
  Future<void> prewarmNeural() async {
    if (!isNeuralConfigured || preparing) return;
    if (!await isNeuralDownloaded()) return;
    preparing = true;
    notifyListeners();
    try {
      await _neural.ensureReady();
    } catch (_) {
      // Stay quiet; playback will surface the error later.
    } finally {
      preparing = false;
      notifyListeners();
    }
  }

  /// Whether the currently selected offline voice is downloaded.
  Future<bool> isNeuralDownloaded() async =>
      _neuralVoiceId.isNotEmpty && await _voiceStore.isDownloaded(_neuralVoiceId);

  Future<void> play() async {
    if (_words.isEmpty) return;
    _session++;
    final session = _session;
    // If a previous playback loop still holds the lock (e.g. tap-to-seek
    // stopped it but its chunk hasn't unwound yet), wait for it to release
    // instead of silently dropping this play request. A newer session
    // (stop/pause/another play) supersedes this request.
    if (_playLock) {
      // Silence the outgoing chunk so its loop unwinds promptly instead
      // of playing to the end of the chunk.
      await _stopSpeakingInternal();
    }
    var waited = 0;
    while (_playLock && waited < 250) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      waited++;
      if (session != _session) return;
    }
    if (session != _session) return;
    _playLock = true;
    _playOwnerSession = session;
    try {
      _engineWarning = null;
      _fallbackTimer?.cancel();
      await _stopSpeakingInternal();
      if (session != _session) return;
      _hasWordProgress = false;
      _setState(TtsState.playing);
      _updateMediaSession();

      await log.event('tts', 'play session=$session neural=$isNeuralConfigured words=${_words.length}');

      if (isNeuralConfigured) {
        await _playChunkedNeural(session);
      } else {
        await _speakSystemLoop(session);
      }
    } finally {
      if (_playOwnerSession == session) {
        _playLock = false;
        _playOwnerSession = -1;
      }
    }
  }

  bool _playLock = false;
  int _playOwnerSession = -1;

  /// The exact text sent to the TTS engine for the chunk currently being
  /// spoken. Consumed by the reader's "Text being read" panel.
  String _currentUtterance = '';
  String get currentUtterance => _currentUtterance;

  /// Logs the first and last [edge] characters of a chunk's text (the rest is
  /// elided so long chunks don't flood the debug log).
  Future<void> _logChunkEdges(
      String label, int ci, String text, [int edge = 20]) async {
    if (text.length <= edge * 2) {
      await log.event('tts', '$label chunk $ci "$text"');
      return;
    }
    final head = text.substring(0, edge);
    final tail = text.substring(text.length - edge);
    await log.event('tts',
        '$label chunk $ci len=${text.length} head="$head" tail="$tail"');
  }

  /// Sets the currently-spoken utterance and notifies listeners so the reader
  /// can refresh its "Text being read" panel.
  void _trackUtterance(String text) {
    if (_currentUtterance == text) return;
    _currentUtterance = text;
    notifyListeners();
  }

  /// Neural: pre-warm engine, chunk, synthesize+play with timeline.
  Future<void> _playChunkedNeural(int session) async {
    if (!await isNeuralDownloaded()) {
      _emitPlaybackError(
          'The $_neuralVoiceId offline voice isn\'t downloaded yet.');
      await _speakSystemLoop(session);
      return;
    }
    final voiceId = _neuralVoiceId;

    if (!_neural.isReady) {
      preparing = true;
      notifyListeners();
      try {
        await _neural.ensureReady();
      } catch (e) {
        _emitPlaybackError('The offline voice could not be loaded. Please try reopening the book.');
        preparing = false;
        notifyListeners();
        await _speakSystemLoop(session);
        return;
      } finally {
        preparing = false;
        notifyListeners();
      }
    }

    final chunks = ChunkBuilder.build(_words, startWordIndex: _currentWordIndex);
    await log.event('tts', 'neural chunks=${chunks.length}');

    // Prefetch holds the in-flight FUTURE for the next chunk, not the
    // finished clip. Storing the clip raced: if playback ended before
    // the prefetch synth finished, the loop synthesized the same chunk
    // a second time (queueing duplicate work in the single worker ->
    // growing gaps), and the late prefetch result then overwrote the
    // variable so the *previous* chunk played again (repeats).
    Future<NeuralClip>? prefetchFuture;
    var consecutiveFailures = 0;
    var skipWarningShown = false;
    for (var ci = 0; ci < chunks.length; ci++) {
      if (session != _session || _state != TtsState.playing) return;
      final chunk = chunks[ci];
      final text = _pronounced(chunk.map((w) => w.text).join(' '));
      _chunkWordOffsets = _computeWordOffsets(chunk, text);
      _trackUtterance(text);
      await _logChunkEdges('neural', ci, text);

      if (!_hasSpeakableText(text)) {
        // Punctuation-only corrupt fragment: nothing to say. Skip it
        // silently instead of letting the phonemizer fail the chunk.
        await log.event('tts', 'neural chunk $ci skipped (no speakable text)');
        prefetchFuture = null;
        _currentWordIndex = chunk.last.index + 1;
        onWordChanged?.call(_currentWordIndex);
        notifyListeners();
        continue;
      }

      final sw = Stopwatch()..start();
      NeuralClip clip;
      try {
        if (prefetchFuture != null) {
          clip = await prefetchFuture;
          prefetchFuture = null;
          log.info('tts: neural chunk $ci prefetched');
        } else {
          clip = await _neural.synthesize(voiceId: voiceId, text: text, speed: _uiSpeed);
        }
      } catch (e) {
        // One bad sentence must not stop the book: log it, show one
        // simple message, skip to the next sentence. Only fall back
        // to the system voice after repeated consecutive failures
        // (which points at a dead engine, not a corrupt chunk).
        await log.error('tts neural chunk $ci synth failed, skipping: $e');
        consecutiveFailures++;
        prefetchFuture = null;
        if (consecutiveFailures >= 3) {
          _emitPlaybackError('The offline voice failed. Using the phone voice instead.');
          await _speakSystemLoop(session);
          return;
        }
        if (!skipWarningShown) {
          skipWarningShown = true;
          _emitPlaybackError('A sentence could not be read aloud — skipping it.');
        }
        _currentWordIndex = chunk.last.index + 1;
        onWordChanged?.call(_currentWordIndex);
        notifyListeners();
        continue;
      }
      consecutiveFailures = 0;
      final synthMs = sw.elapsedMilliseconds;
      await log.event('tts',
          'neural chunk $ci text=${text.length}c synth=${synthMs}ms dur=${clip.duration.inMilliseconds}ms');

      // Prefetch next chunk while playing current
      if (ci + 1 < chunks.length) {
        final nextText = _pronounced(chunks[ci + 1].map((w) => w.text).join(' '));
        final future =
            _neural.synthesize(voiceId: voiceId, text: nextText, speed: _uiSpeed);
        // Errors surface when the future is awaited in the next
        // iteration; this branch only prevents an unhandled-async-error
        // report if playback stops before the prefetch is awaited.
        unawaited(future.then((_) {}, onError: (_) {}));
        prefetchFuture = future;
      }

      _startNeuralTimeline(chunk, clip.duration);
      try {
        final beforePlay = Stopwatch()..start();
        await _neural.playClip(clip);
        final gapMs = beforePlay.elapsedMilliseconds - clip.duration.inMilliseconds;
        await log.event('tts',
            'neural chunk $ci played gap=${gapMs > 0 ? '+${gapMs}ms' : '${gapMs}ms'}');
      } catch (e) {
        await log.error('tts neural chunk $ci playback failed, skipping: $e');
        consecutiveFailures++;
        prefetchFuture = null;
        if (consecutiveFailures >= 3) {
          _emitPlaybackError('The offline voice failed. Using the phone voice instead.');
          await _speakSystemLoop(session);
          return;
        }
        if (!skipWarningShown) {
          skipWarningShown = true;
          _emitPlaybackError('A sentence could not be read aloud — skipping it.');
        }
        _fallbackTimer?.cancel();
        if (session != _session || _state != TtsState.playing) return;
        _currentWordIndex = chunk.last.index + 1;
        onWordChanged?.call(_currentWordIndex);
        notifyListeners();
        continue;
      }
      _fallbackTimer?.cancel();
      if (session != _session || _state != TtsState.playing) return;
      _currentWordIndex = chunk.last.index + 1;
      onWordChanged?.call(_currentWordIndex);
      notifyListeners();
    }
    if (session == _session && _state == TtsState.playing) _finish();
  }

  /// True when [text] contains at least one letter/digit a phonemizer
  /// can say. Punctuation-only fragments from corrupt extraction have
  /// none and would fail synthesis with "No phonemes produced".
  static bool _hasSpeakableText(String text) {
    for (final r in text.runes) {
      final isTamil = r >= 0x0B80 && r <= 0x0BFF;
      final isLatin =
          (r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A) || (r >= 0xC0 && r <= 0x24F);
      final isDigit = r >= 0x30 && r <= 0x39;
      if (isTamil || isLatin || isDigit) return true;
    }
    return false;
  }

  void _finish() {
    _fallbackTimer?.cancel();
    _setState(TtsState.stopped);
    _updateMediaSession(paused: true);
    onFinished?.call();
  }

  List<_WordOffset> _computeWordOffsets(
      List<WordToken> chunk, String utterance) {
    final offsets = <_WordOffset>[];
    var cursor = 0;
    for (final w in chunk) {
      final pos = utterance.indexOf(w.text, cursor);
      final start = pos >= 0 ? pos : cursor;
      final end = start + w.text.length;
      offsets.add(_WordOffset(wordIndex: w.index, start: start, end: end));
      cursor = end;
    }
    return offsets;
  }

  void _onTtsProgress(int start, int end, String word) {
    if (_state != TtsState.playing) return;
    _WordOffset? best;
    var bestDistance = 1 << 30;
    for (final o in _chunkWordOffsets) {
      final distance = start < o.start
          ? o.start - start
          : (start > o.end ? start - o.end : 0);
      if (distance < bestDistance) {
        bestDistance = distance;
        best = o;
      }
    }
    if (best != null) _setCurrentWord(best.wordIndex);
  }

  void _setCurrentWord(int index) {
    if (index == _currentWordIndex) return;
    _currentWordIndex = index;
    onWordChanged?.call(index);
    _updateMediaSession();
    notifyListeners();
  }

  void _startFallbackTimer(List<WordToken> chunk) {
    _fallbackTimer?.cancel();
    var i = 0;
    final msPerWord = (350 / _uiSpeed).round().clamp(120, 1200);
    _fallbackTimer = Timer.periodic(Duration(milliseconds: msPerWord), (timer) {
      if (_state != TtsState.playing) {
        timer.cancel();
        return;
      }
      if (_hasWordProgress) return;
      if (i >= chunk.length) {
        timer.cancel();
        return;
      }
      _setCurrentWord(chunk[i].index);
      i++;
    });
  }

  void _startNeuralTimeline(List<WordToken> chunk, Duration duration) {
    _fallbackTimer?.cancel();
    final weights = chunk
        .map((w) => math.max(1, w.text.runes.length))
        .toList(growable: false);
    final totalWeight = weights.fold<int>(0, (a, b) => a + b);
    final totalMs = duration.inMilliseconds;
    final elapsed = Stopwatch()..start();
    _setCurrentWord(chunk.first.index);
    _fallbackTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (_state != TtsState.playing) {
        timer.cancel();
        return;
      }
      final fraction = totalMs <= 0
          ? 1.0
          : (elapsed.elapsedMilliseconds / totalMs).clamp(0.0, 1.0);
      var acc = 0.0;
      var target = chunk.last;
      for (var i = 0; i < chunk.length; i++) {
        acc += weights[i] / totalWeight;
        if (fraction <= acc) {
          target = chunk[i];
          break;
        }
      }
      _setCurrentWord(target.index);
    });
  }

  List<_WordOffset> _chunkWordOffsets = const [];

  Future<void> _speakSystemLoop(int session) async {
    try {
      final voices = await _tts.getVoices;
      if (voices is List && voices.isNotEmpty) {
        final first = voices.first;
        if (first is Map) {
          final lang = first['locale'] ?? first['language'] ?? 'en-US';
          if (lang is String && lang.isNotEmpty) {
            await _tts.setLanguage(lang);
          }
        }
      }
    } catch (_) {}

    final chunks = ChunkBuilder.build(_words, startWordIndex: _currentWordIndex);
    await log.event('tts', 'system chunks=${chunks.length} words=${_words.length}');

    for (var ci = 0; ci < chunks.length; ci++) {
      if (session != _session || _state != TtsState.playing) return;
      final chunk = chunks[ci];
      final utterance = _pronounced(chunk.map((w) => w.text).join(' '));
      _chunkWordOffsets = _computeWordOffsets(chunk, utterance);
      _trackUtterance(utterance);
      await _logChunkEdges('system', ci, utterance);
      _hasWordProgress = false;
      _startFallbackTimer(chunk);

      try {
        await _tts.speak(utterance);
        if (!_hasWordProgress) {
          await Future<void>.delayed(
            Duration(milliseconds: (utterance.length * 60 / _uiSpeed).round().clamp(500, 15000)),
          );
        }
      } catch (e) {
        await log.error('tts speak failed: $e');
        _emitPlaybackError('System voice speak failed: $e');
        _fallbackTimer?.cancel();
        if (session == _session) _setState(TtsState.stopped);
        return;
      }
      _fallbackTimer?.cancel();
      if (session != _session || _state != TtsState.playing) return;

      _currentWordIndex = chunk.last.index + 1;
      onWordChanged?.call(_currentWordIndex);
      _updateMediaSession();
      notifyListeners();
    }

    if (session == _session && _state == TtsState.playing) _finish();
  }

  Future<void> pause() async {
    _session++;
    _fallbackTimer?.cancel();
    // Neural audio plays through the _neural player, so it must be
    // paused too — otherwise the chunk keeps sounding until it ends.
    if (isNeuralConfigured) await _neural.pause();
    try {
      await _tts.stop();
    } catch (e) {
      _emitPlaybackError('System stop during pause failed: $e');
    }
    _setState(TtsState.paused);
    _updateMediaSession(paused: true);
  }

  Future<void> stop() async {
    _session++;
    _fallbackTimer?.cancel();
    if (isNeuralConfigured) await _neural.stop();
    try {
      await _tts.stop();
    } catch (e) {
      _emitPlaybackError('System stop failed: $e');
    }
    _setState(TtsState.stopped);
    _updateMediaSession(paused: true);
  }

  Future<void> _stopSpeakingInternal() async {
    _fallbackTimer?.cancel();
    if (isNeuralConfigured) await _neural.stop();
    try {
      await _tts.stop();
    } catch (_) {}
  }

  Future<void> nextSentence() async {
    if (_words.isEmpty) return;
    final currentSentence =
        _words[_currentWordIndex.clamp(0, _words.length - 1)].sentenceIndex;
    final next = _words.indexWhere((w) =>
        w.index > _currentWordIndex && w.sentenceIndex > currentSentence);
    if (next >= 0) {
      _currentWordIndex = next;
      onWordChanged?.call(_currentWordIndex);
      notifyListeners();
      if (_state == TtsState.playing) await play();
      _updateMediaSession(paused: _state != TtsState.playing);
    }
  }

  Future<void> previousSentence() async {
    if (_words.isEmpty) return;
    final currentSentence =
        _words[_currentWordIndex.clamp(0, _words.length - 1)].sentenceIndex;
    // Go to start of current sentence; if already there, go to previous.
    final currentStart =
        _words.indexWhere((w) => w.sentenceIndex == currentSentence);
    final targetSentence = (_currentWordIndex <= currentStart + 1)
        ? (currentSentence - 1)
        : currentSentence;
    final prev = _words.indexWhere((w) => w.sentenceIndex == targetSentence);
    _currentWordIndex = prev >= 0 ? prev : 0;
    onWordChanged?.call(_currentWordIndex);
    notifyListeners();
    if (_state == TtsState.playing) await play();
    _updateMediaSession(paused: _state != TtsState.playing);
  }

  Future<void> jumpToWord(int wordIndex) async {
    if (_words.isEmpty) return;
    _currentWordIndex = wordIndex.clamp(0, _words.length - 1);
    onWordChanged?.call(_currentWordIndex);
    notifyListeners();
    if (_state == TtsState.playing) {
      // Restart from the tapped word: stop the current chunk audio first
      // (stop() supersedes the old session; play() waits for its loop to
      // release the lock, then starts from _currentWordIndex).
      await stop();
      await play();
    } else {
      _updateMediaSession(paused: true);
    }
  }

  void _setState(TtsState s) {
    if (_state == s) return;
    _state = s;
    notifyListeners();
  }

  void _updateMediaSession({bool paused = false}) {
    final word = currentWord;
    audioHandler.setPlaybackState(
      playing: _state == TtsState.playing && !paused,
      title: _bookTitle.isEmpty ? 'ReadsnView' : _bookTitle,
      subtitle: word?.text ?? '',
    );
  }

  @override
  void dispose() {
    _fallbackTimer?.cancel();
    try {
      _tts.stop();
    } catch (_) {}
    _neural.dispose();
    super.dispose();
  }
}

class _WordOffset {
  const _WordOffset(
      {required this.wordIndex, required this.start, required this.end});
  final int wordIndex;
  final int start;
  final int end;
}
