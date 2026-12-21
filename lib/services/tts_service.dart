import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';

import '../core/debug_log.dart';
import '../models/word_token.dart';
import 'audio_handler.dart';
import 'chunk_builder.dart';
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
  bool get isNeuralConfigured => _neuralLanguage == 'en';
  String? get neuralError => _neural.lastError;

  /// Restart the offline engine so newly downloaded voices are picked up.
  Future<void> resetNeural() => _neural.reset();
+
+  /// Public helper used by UI when a voice or language change occurs.
+  /// It resets the neural engine before applying the new configuration,
+  /// guaranteeing a fresh isolate that reads the latest model files.
+  Future<void> selectVoice(String languageCode, {int? sid}) async {
+    await resetNeural();
+    final normalizedSid = sid ?? (languageCode == 'en' ? 6 : 0);
+    configureNeural(languageCode: languageCode, sid: normalizedSid);
+  }

  static int neuralSidForVoiceId(String voiceId) {
    if (voiceId == 'en-gb-northern-male') return 9;
    return 6;
  }

  static String neuralVoiceIdFor(String languageCode, int sid) {
    final code = languageSubtag(languageCode);
    if (code == 'en') return sid == 9 ? 'en-gb-northern-male' : 'en-us-ryan';
    return '';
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

  // ... The rest of the file remains unchanged (trimmed for brevity)

}
