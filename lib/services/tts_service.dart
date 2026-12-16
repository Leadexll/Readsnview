import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../models/word_token.dart';
import 'audio_handler.dart';

enum TtsState { stopped, playing, paused }

/// Wraps flutter_tts and exposes word-progress events aligned to our
/// [WordToken] list.
class TtsService extends ChangeNotifier {
  TtsService({required this.audioHandler});

  final ReadsnViewAudioHandler audioHandler;
  final FlutterTts _tts = FlutterTts();

  TtsState _state = TtsState.stopped;
  TtsState get state => _state;

  double _rate =
      0.5; // flutter_tts uses 0.0-1.0 on Android; we map from 0.5x-2x.
  double get speed => _uiSpeed;
  double _uiSpeed = 1.0;

  List<WordToken> _words = const [];
  int _currentWordIndex = 0;
  int get currentWordIndex => _currentWordIndex;

  WordToken? get currentWord =>
      (_currentWordIndex >= 0 && _currentWordIndex < _words.length)
          ? _words[_currentWordIndex]
          : null;

  String _bookTitle = '';
  bool _hasWordProgress = false;
  Timer? _fallbackTimer;
  bool _chunkCancelled = false;
  int _session = 0;

  // Callbacks for the reader.
  void Function(int wordIndex)? onWordChanged;
  void Function()? onFinished;

  Future<void> init() async {
    // We chain chunks manually from the completion handler.
    await _tts.awaitSpeakCompletion(false);
    await _tts.setSpeechRate(_rate);
    await _tts.setPitch(1.0);

    _tts.setStartHandler(() {
      _setState(TtsState.playing);
    });
    _tts.setCompletionHandler(() {
      // Chunk completed; advance to next chunk if we are still playing.
      if (_chunkCancelled) return;
      if (_state != TtsState.playing) return;
      final nextIndex = _chunkEndWordIndex + 1;
      if (nextIndex < _words.length) {
        _currentWordIndex = nextIndex;
        onWordChanged?.call(_currentWordIndex);
        notifyListeners();
        // Speak next chunk asynchronously.
        _speakFromCurrent();
      } else {
        _fallbackTimer?.cancel();
        _setState(TtsState.stopped);
        onFinished?.call();
      }
    });
    _tts.setCancelHandler(() {
      _fallbackTimer?.cancel();
      // Don't force stopped here; pause/stop handle state explicitly.
    });
    _tts.setPauseHandler(() {
      _fallbackTimer?.cancel();
      _setState(TtsState.paused);
    });
    _tts.setContinueHandler(() {
      _setState(TtsState.playing);
    });
    _tts.setErrorHandler((msg) {
      _fallbackTimer?.cancel();
      if (_state == TtsState.playing) {
        _setState(TtsState.stopped);
      }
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
    notifyListeners();
  }

  Future<void> setSpeed(double uiSpeed) async {
    _uiSpeed = uiSpeed.clamp(0.5, 2.0);
    // Map 0.5x-2.0x to flutter_tts Android range roughly 0.25-1.0.
    _rate = (_uiSpeed / 2.0).clamp(0.1, 1.0);
    await _tts.setSpeechRate(_rate);
    notifyListeners();
  }

  Future<List<dynamic>> getVoices() async {
    final voices = await _tts.getVoices;
    return (voices as List?) ?? const [];
  }

  Future<List<dynamic>> getLanguages() async {
    try {
      final languages = await _tts.getLanguages;
      return (languages as List?) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  Future<void> setVoice(Map<String, String> voice) async {
    await _tts.setVoice(voice);
  }

  Future<void> setLanguage(String locale) async {
    final tag = locale.trim().replaceAll('_', '-');
    if (tag.isEmpty) return;
    await _tts.setLanguage(tag);
  }

  Future<void> play() async {
    if (_words.isEmpty) return;
    _session++;
    _chunkCancelled = true; // cancel any in-flight completion handling
    await _stopSpeakingInternal();
    _chunkCancelled = false;
    _setState(TtsState.playing);
    _hasWordProgress = false;
    await _speakFromCurrent();
    _updateMediaSession();
  }

  int _chunkEndWordIndex = 0;

  Future<void> _speakFromCurrent() async {
    if (_state != TtsState.playing) return;
    if (_currentWordIndex >= _words.length) {
      _setState(TtsState.stopped);
      onFinished?.call();
      return;
    }
    final chunk = _currentChunk();
    _chunkEndWordIndex = chunk.last.index;
    final utterance = chunk.map((w) => w.text).join(' ');
    _chunkWordOffsets = _computeWordOffsets(chunk, utterance);

    _startFallbackTimer(chunk);

    final session = _session;
    await _tts.speak(utterance);
    // If awaitSpeakCompletion is true, we get here after chunk finishes.
    // The completion handler also fires; guard with session/cancel.
    if (session != _session) return;
  }

  List<_WordOffset> _chunkWordOffsets = const [];

  List<WordToken> _currentChunk() {
    final start = _currentWordIndex;
    final endSentence = _words[start].sentenceIndex;
    final chunk = <WordToken>[];
    for (var i = start; i < _words.length && chunk.length < 60; i++) {
      chunk.add(_words[i]);
      // Stop after finishing the current sentence (and a bit of next) to keep
      // utterances responsive for prev/next.
      if (_words[i].sentenceIndex > endSentence && chunk.length >= 5) {
        break;
      }
    }
    return chunk.isEmpty ? [_words[start]] : chunk;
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
    // Pick the word whose character range is closest to the reported start.
    // A permissive upper bound (e.g. end + 2) wrongly matched the previous
    // word, because consecutive words are separated by a single space.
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
      if (_hasWordProgress) return; // real events are driving.
      if (i >= chunk.length) {
        timer.cancel();
        return; // completion handler will advance chunk
      }
      _setCurrentWord(chunk[i].index);
      i++;
    });
  }

  Future<void> pause() async {
    _session++;
    _chunkCancelled = true;
    _fallbackTimer?.cancel();
    try {
      await _tts.pause();
    } catch (_) {
      await _tts.stop();
    }
    _setState(TtsState.paused);
    _updateMediaSession(paused: true);
  }

  Future<void> stop() async {
    _session++;
    _chunkCancelled = true;
    _fallbackTimer?.cancel();
    await _tts.stop();
    _setState(TtsState.stopped);
    _updateMediaSession(paused: true);
  }

  Future<void> _stopSpeakingInternal() async {
    _fallbackTimer?.cancel();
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
    _tts.stop();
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
