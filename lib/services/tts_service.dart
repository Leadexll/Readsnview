import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';

import '../core/debug_log.dart';
import '../models/word_token.dart';
import 'audio_handler.dart';
import 'cloud_tts_service.dart';
import 'cloud_voice_settings.dart';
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
    CloudTtsService? cloudTts,
    NeuralVoiceStore? voiceStore,
  })  : _neural = neural ?? NeuralTtsEngine(),
        _cloudTts = cloudTts,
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
  int _neuralSid = 6;
  String _neuralVoiceId = 'en-us-ryan';
  bool preparing = false;
  bool get isNeuralConfigured =>
      _neuralLanguage == 'en' || _neuralLanguage == 'ta';
  String? get neuralError => _neural.lastError;

  /// Per-language offline voice: en uses sid 9 for the UK male model.
  static String neuralVoiceIdFor(String languageCode, int sid) {
    return switch (languageSubtag(languageCode)) {
      'ta' => 'ta-in-rasa',
      'en' => sid == 9 ? 'en-gb-northern-male' : 'en-us-ryan',
      _ => '',
    };
  }

  static int neuralSidForVoiceId(String voiceId) {
    if (voiceId == 'ta-in-rasa') return 0;
    if (voiceId == 'en-gb-northern-male') return 9;
    return 6;
  }

  String get neuralVoiceId => _neuralVoiceId;

  /// Human-readable reason the last chosen offline/cloud engine failed (then
  /// fell back to the system voice). Consumed by the reader to show a message.
  String? _engineWarning;
  String? get engineWarning => _engineWarning;

  // Cloud voice configuration
  String _cloudLanguage = '';
  String _cloudLocale = '';
  String _cloudVoiceName = '';
  String _cloudProviderId = '';
  CloudTtsService? _cloudTts;

  bool get isCloudConfigured =>
      _cloudLanguage.isNotEmpty && _cloudVoiceName.isNotEmpty;

  bool _hasWordProgress = false;
  Timer? _fallbackTimer;
  int _session = 0;

  // Callbacks for the reader.
  void Function(int wordIndex)? onWordChanged;
  void Function()? onFinished;

  /// Fired on any TTS platform error so the reader can show a SnackBar.
  void Function(String message)? onPlaybackError;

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

  /// Configures a cloud TTS voice for [languageCode].
  ///
  /// [voiceName] is the provider-specific voice identifier (e.g., 'hi-IN-Neural2-A').
  /// [providerId] identifies the cloud provider (e.g., 'google').
  /// [languageLocale] is the full provider locale (e.g. 'hi-IN'); defaults to
  /// [languageCode] when omitted.
  void configureCloudVoice({
    required String languageCode,
    required String voiceName,
    required String providerId,
    String? languageLocale,
    CloudTtsService? cloudTts,
  }) {
    final code = languageSubtag(languageCode);
    if (code.isEmpty) {
      _cloudLanguage = '';
      _cloudLocale = '';
      notifyListeners();
      return;
    }
    final locale = (languageLocale ?? languageCode).trim();
    if (_cloudLanguage == code &&
        _cloudLocale == locale &&
        _cloudVoiceName == voiceName &&
        _cloudProviderId == providerId) {
      return;
    }
    _cloudLanguage = code;
    _cloudLocale = locale.isNotEmpty ? locale : code;
    _cloudVoiceName = voiceName;
    _cloudProviderId = providerId;
    if (cloudTts != null) {
      _cloudTts = cloudTts;
    }
    notifyListeners();
  }

  void disableCloudVoice() {
    if (_cloudLanguage.isEmpty) return;
    _cloudLanguage = '';
    _cloudLocale = '';
    _cloudVoiceName = '';
    _cloudProviderId = '';
    notifyListeners();
  }

  /// Called when the stored Google API key changes (save or clear).
  void updateCloudApiKey(String? apiKey) {
    if (apiKey == null || apiKey.isEmpty) {
      _cloudTts = null;
    } else {
      _cloudTts = CloudTtsService(googleApiKey: apiKey);
    }
  }

  Future<CloudTtsService?> _currentCloudTts() async {
    if (_cloudTts != null) return _cloudTts;
    final settings = CloudVoiceSettings();
    await settings.init();
    if (!settings.isGoogleConfigured) return null;
    _cloudTts = CloudTtsService(googleApiKey: settings.googleApiKey);
    return _cloudTts;
  }

  /// Fetch cloud voices through the provider, filtered to [languageCode] as a
  /// language-code prefix (e.g. 'en' matches en-US, en-GB, ...).
  ///
  /// Rethrows so callers can surface the HTTP status/body to the user.
  Future<List<CloudVoice>> listCloudVoices({String? languageCode}) async {
    final service = await _currentCloudTts();
    if (service == null) return const [];
    return service.listVoices(languageCode: languageCode);
  }

  /// Synthesize a short sample for the given cloud voice and play it.
  /// Returns null on success or the error message.
  Future<String?> playCloudSample({
    required String voiceName,
    required String languageCode,
  }) async {
    final service = await _currentCloudTts();
    if (service == null) return 'Cloud TTS not configured';
    try {
      final audio = await service.synthesize(
        providerId: 'google',
        text: 'Hello, this is a sample of the selected voice.',
        languageCode: languageCode,
        voiceName: voiceName,
        speed: 1.0,
      );
      await _neural.playFileFromBytes(audio);
      return null;
    } catch (e) {
      return '$e';
    }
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
    _engineWarning = null;
    final session = _session;
    _fallbackTimer?.cancel();
    await _stopSpeakingInternal();
    if (session != _session) return;
    _hasWordProgress = false;
    _setState(TtsState.playing);
    _updateMediaSession();

    await log.event('tts', 'play session=$session cloud=$isCloudConfigured neural=$isNeuralConfigured words=${_words.length}');

    if (isCloudConfigured) {
      await _playCloud(session);
    } else if (isNeuralConfigured) {
      await _playNeural(session);
    } else {
      await _speakSystemLoop(session);
    }
  }

  List<WordToken> _currentChunk() {
    final start = _currentWordIndex.clamp(0, _words.length - 1);
    final sentence = _words[start].sentenceIndex;
    final chunk = <WordToken>[];
    for (var i = start; i < _words.length && chunk.length < 80; i++) {
      if (_words[i].sentenceIndex != sentence) break;
      chunk.add(_words[i]);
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

  List<_WordOffset> _chunkWordOffsets = const [];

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
      if (_hasWordProgress) return; // real events are driving.
      if (i >= chunk.length) {
        timer.cancel();
        return; // loop advances the chunk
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

  Future<void> _playNeural(int session) async {
    if (!await isNeuralDownloaded()) {
      _emitPlaybackError(
          'The $_neuralVoiceId offline voice isn\'t downloaded yet. '
          'Download it in the voice menu, or pick Google Cloud / system.');
      await _speakSystemLoop(session);
      return;
    }
    final voiceId = _neuralVoiceId;

    if (preparing == false && _neural.lastError == null && !_neural.isReady) {
      preparing = true;
      notifyListeners();
      try {
        await _neural.ensureReady();
      } catch (e) {
        _emitPlaybackError('Offline voice unavailable: $e'
            '${_neural.lastError != null ? ' (${_neural.lastError})' : ''}');
        preparing = false;
        notifyListeners();
        _fallbackToSystem();
        await _speakSystemLoop(session);
        return;
      } finally {
        preparing = false;
        notifyListeners();
      }
    }

    while (session == _session && _state == TtsState.playing) {
      if (_currentWordIndex >= _words.length) break;
      final chunk = _currentChunk();
      if (chunk.isEmpty) break;
      final text = chunk.map((w) => w.text).join(' ');

      NeuralClip clip;
      try {
        clip = await _neural.synthesize(
          voiceId: voiceId,
          text: text,
          speed: _uiSpeed,
        );
      } catch (e) {
        _emitPlaybackError('Offline voice synthesis failed: $e');
        _fallbackToSystem();
        await _speakSystemLoop(session);
        return;
      }
      if (session != _session || _state != TtsState.playing) return;

      _startNeuralTimeline(chunk, clip.duration);
      try {
        await _neural.playClip(clip);
      } catch (e) {
        _emitPlaybackError('Offline voice playback failed: $e');
        _fallbackToSystem();
        await _speakSystemLoop(session);
        return;
      }
      _fallbackTimer?.cancel();
      if (session != _session || _state != TtsState.playing) return;

      _currentWordIndex = chunk.last.index + 1;
      onWordChanged?.call(_currentWordIndex);
      notifyListeners();
    }

    if (session == _session && _state == TtsState.playing) {
      _fallbackTimer?.cancel();
      _setState(TtsState.stopped);
      _updateMediaSession(paused: true);
      onFinished?.call();
    }
  }

  bool _fallbackToSystem() {
    _neuralLanguage = '';
    return true;
  }

  Future<void> _playCloud(int session) async {
    final service = await _currentCloudTts();
    if (service == null) {
      // Cloud TTS not configured; fall back to system.
      await _speakSystemLoop(session);
      return;
    }

    // Provider-language code for the request (full Google locale, e.g. hi-IN).
    final languageCode = _cloudLocale.isNotEmpty
        ? _cloudLocale
        : (_cloudLanguage == 'en' ? 'en-US' : 'ta-IN');

    while (session == _session && _state == TtsState.playing) {
      if (_currentWordIndex >= _words.length) break;
      final chunk = _currentChunk();
      if (chunk.isEmpty) break;
      final text = chunk.map((w) => w.text).join(' ');

      Uint8List audioBytes;
      try {
        audioBytes = await service.synthesize(
          providerId: _cloudProviderId,
          text: text,
          languageCode: languageCode,
          voiceName: _cloudVoiceName,
          speed: _uiSpeed,
        );
      } catch (e) {
        _emitPlaybackError('Cloud voice failed: $e');
        debugPrint('Cloud TTS error: $e');
        _fallbackToCloudError();
        await _speakSystemLoop(session);
        return;
      }
      if (session != _session || _state != TtsState.playing) return;

      // Play the audio using just_audio via NeuralTtsEngine's player
      // For now, we'll use a simpler approach: write to temp file and play
      try {
        await _playCloudAudio(audioBytes, chunk, session);
      } catch (e) {
        _emitPlaybackError('Cloud voice playback failed: $e');
        debugPrint('Cloud audio playback error: $e');
        _fallbackToCloudError();
        await _speakSystemLoop(session);
        return;
      }
      if (session != _session || _state != TtsState.playing) return;

      _currentWordIndex = chunk.last.index + 1;
      onWordChanged?.call(_currentWordIndex);
      notifyListeners();
    }

    if (session == _session && _state == TtsState.playing) {
      _setState(TtsState.stopped);
      _updateMediaSession(paused: true);
      onFinished?.call();
    }
  }

  Future<void> _playCloudAudio(
    Uint8List audioBytes,
    List<WordToken> chunk,
    int session,
  ) async {
    // Write audio to temp file and play with just_audio
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/readsnview_cloud_${DateTime.now().millisecondsSinceEpoch}.wav');
    await file.writeAsBytes(audioBytes);

    // Use the neural engine's player for playback
    await _neural.playFile(file.path);

    // Clean up temp file
    try {
      await file.delete();
    } catch (_) {}
  }

  void _fallbackToCloudError() {
    _cloudLanguage = '';
    _cloudVoiceName = '';
    _cloudProviderId = '';
  }

  Future<void> _speakSystemLoop(int session) async {
    // Ensure flutter_tts has a language set; without it, speak() returns
    // instantly and the highlight flies through all words silently.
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

    await log.event('tts', 'system loop start, words=${_words.length}');

    while (session == _session &&
        _state == TtsState.playing &&
        _currentWordIndex < _words.length) {
      final chunk = _currentChunk();
      if (chunk.isEmpty) break;
      final utterance = chunk.map((w) => w.text).join(' ');
      _chunkWordOffsets = _computeWordOffsets(chunk, utterance);
      _hasWordProgress = false;
      _startFallbackTimer(chunk);

      try {
        await _tts.speak(utterance);
        // If speak returned without any progress events, the TTS engine
        // may not be installed for this language. Add a grace period
        // so the fallback timer can drive highlights instead of racing.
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

    if (session == _session && _state == TtsState.playing) {
      _fallbackTimer?.cancel();
      _setState(TtsState.stopped);
      _updateMediaSession(paused: true);
      onFinished?.call();
    }
  }

  Future<void> pause() async {
    _session++;
    _fallbackTimer?.cancel();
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
