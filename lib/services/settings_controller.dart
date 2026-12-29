import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/app_theme.dart';
import 'language_names.dart';
import 'text_cleanup.dart';

/// A remembered voice choice for one language.
class VoiceChoice {
  const VoiceChoice({
    required this.auto,
    required this.voice,
    required this.locale,
  });

  const VoiceChoice.auto({this.locale = ''})
      : auto = true,
        voice = const <String, String>{};

  final bool auto;
  final Map<String, String> voice;
  final String locale;

  Map<String, dynamic> toJson() => {
        'auto': auto,
        'voice': voice,
        'locale': locale,
      };

  static VoiceChoice? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final auto = raw['auto'] == true;
    final voiceRaw = raw['voice'];
    final voice = <String, String>{};
    if (voiceRaw is Map) {
      for (final entry in voiceRaw.entries) {
        voice['${entry.key}'] = '${entry.value}';
      }
    }
    final locale = raw['locale']?.toString() ?? '';
    if (!auto && (voice['name'] == null || voice['name']!.isEmpty)) {
      return null;
    }
    return VoiceChoice(auto: auto, voice: voice, locale: locale);
  }
}

/// Persists user preferences that are unrelated to the book database.
class SettingsController extends ChangeNotifier {
  static const String _appLocaleKey = 'app_locale';
  static const String _onboardingSeenKey = 'onboarding_seen';
  static const String _recentLanguagesKey = 'recent_languages';
  static const String _dismissedBannersKey = 'dismissed_voice_banners';
  static const String _voiceChoicesKey = 'voice_choices';
  static const String _themeModeKey = 'theme_mode';
  static const String _neuralVoiceSidsKey = 'neural_voice_sids';
  static const String _cloudVoicesKey = 'cloud_voices';
  static const String _safeReaderKey = 'safe_reader';
  static const String _pronunciationsKey = 'pronunciation_dictionary';
  static const int _maxRecentLanguages = 8;

  SharedPreferences? _prefs;

  String _appLocale = '';
  AppThemeMode _themeMode = AppThemeMode.light;
  bool _onboardingSeen = false;
  bool _safeReader = false;
  final List<String> _recentLanguages = [];
  final Set<String> _dismissedBanners = {};
  final Map<String, VoiceChoice> _choices = {};
  final Map<String, int> _neuralVoiceSids = {};
  final Map<String, String> _cloudVoices = {}; // languageCode -> voiceName
  final Map<String, String> _pronunciations = {}; // word -> replacement spelling

  Locale? get locale {
    switch (_appLocale) {
      case 'en':
        return const Locale('en');
      case 'ta':
        return const Locale('ta');
      default:
        return null;
    }
  }

  /// `''` means follow the system language.
  String get appLocaleCode => _appLocale;

  bool get onboardingSeen => _onboardingSeen;

  AppThemeMode get appThemeMode => _themeMode;

  ThemeMode get materialThemeMode {
    switch (_themeMode) {
      case AppThemeMode.light:
      case AppThemeMode.blackWhite:
      case AppThemeMode.sepia:
        return ThemeMode.light;
      case AppThemeMode.dark:
      case AppThemeMode.trueBlack:
        return ThemeMode.dark;
    }
  }

  ThemeData get lightThemeData => _themeMode == AppThemeMode.blackWhite
      ? AppTheme.blackWhite()
      : AppTheme.light();

  ThemeData get darkThemeData => _themeMode == AppThemeMode.trueBlack
      ? AppTheme.trueBlack()
      : AppTheme.dark();

  List<String> get recentLanguages =>
      List<String>.unmodifiable(_recentLanguages);

  bool get useSafeReader => _safeReader;

  Future<void> setUseSafeReader(bool value) async {
    if (_safeReader == value) return;
    _safeReader = value;
    final prefs = _prefs;
    if (prefs != null) await prefs.setBool(_safeReaderKey, value);
    notifyListeners();
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;

    _safeReader = prefs.getBool(_safeReaderKey) ?? false;

    _appLocale = prefs.getString(_appLocaleKey) ?? '';
    final storedTheme = prefs.getString(_themeModeKey);
    if (storedTheme != null) {
      for (final mode in AppThemeMode.values) {
        if (mode.name == storedTheme) {
          _themeMode = mode;
          break;
        }
      }
    }
    _onboardingSeen = prefs.getBool(_onboardingSeenKey) ?? false;
    _recentLanguages
      ..clear()
      ..addAll(prefs.getStringList(_recentLanguagesKey) ?? const []);
    _dismissedBanners
      ..clear()
      ..addAll(prefs.getStringList(_dismissedBannersKey) ?? const []);
    _choices.clear();

    final rawChoices = prefs.getString(_voiceChoicesKey);
    if (rawChoices != null && rawChoices.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawChoices);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final choice = VoiceChoice.fromJson(entry.value);
            if (choice != null) {
              final code = languageSubtag('${entry.key}');
              if (code.isNotEmpty) _choices[code] = choice;
            }
          }
        }
      } catch (_) {
        // Ignore corrupted preferences and start fresh.
      }
    }

    _neuralVoiceSids.clear();
    final rawSids = prefs.getString(_neuralVoiceSidsKey);
    if (rawSids != null && rawSids.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSids);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final sid = int.tryParse('${entry.value}');
            final code = languageSubtag('${entry.key}');
            if (sid != null && code.isNotEmpty) _neuralVoiceSids[code] = sid;
          }
        }
      } catch (_) {
        // Ignore corrupted preferences and start fresh.
      }
    }

    _cloudVoices.clear();
    final rawCloudVoices = prefs.getString(_cloudVoicesKey);
    if (rawCloudVoices != null && rawCloudVoices.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCloudVoices);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final voiceName = '${entry.value}';
            final code = languageSubtag('${entry.key}');
            if (voiceName.isNotEmpty && code.isNotEmpty) {
              _cloudVoices[code] = voiceName;
            }
          }
        }
      } catch (_) {
        // Ignore corrupted preferences and start fresh.
      }
    }

    _pronunciations.clear();
    final rawPronunciations = prefs.getString(_pronunciationsKey);
    if (rawPronunciations != null && rawPronunciations.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawPronunciations);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final word = '${entry.key}'.trim();
            final replacement = '${entry.value}'.trim();
            if (word.isNotEmpty && replacement.isNotEmpty) {
              _pronunciations[word] = replacement;
            }
          }
        }
      } catch (_) {
        // Ignore corrupted preferences and start fresh.
      }
    }

    notifyListeners();
  }

  Future<void> completeOnboarding() async {
    if (_onboardingSeen) return;
    _onboardingSeen = true;
    final prefs = _prefs;
    if (prefs != null) await prefs.setBool(_onboardingSeenKey, true);
    notifyListeners();
  }

  Future<void> setAppLocale(String code) async {
    final normalized = (code == 'en' || code == 'ta') ? code : '';
    if (_appLocale == normalized) return;
    _appLocale = normalized;
    final prefs = _prefs;
    if (prefs != null) await prefs.setString(_appLocaleKey, _appLocale);
    notifyListeners();
  }

  Future<void> setAppThemeMode(AppThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    final prefs = _prefs;
    if (prefs != null) await prefs.setString(_themeModeKey, mode.name);
    notifyListeners();
  }

  Future<void> addRecentLanguage(String languageCode) async {
    final code = languageSubtag(languageCode);
    if (code.isEmpty) return;
    if (_recentLanguages.isNotEmpty && _recentLanguages.first == code) return;
    _recentLanguages.remove(code);
    _recentLanguages.insert(0, code);
    if (_recentLanguages.length > _maxRecentLanguages) {
      _recentLanguages.removeRange(_maxRecentLanguages, _recentLanguages.length);
    }
    final prefs = _prefs;
    if (prefs != null) {
      await prefs.setStringList(_recentLanguagesKey, _recentLanguages);
    }
    notifyListeners();
  }

  /// Chosen bundled neural voice (0-based speaker id) for [languageCode].
  ///
  /// Default: English -> 6 (am_michael, US male); Tamil -> 0.
  int neuralVoiceSidFor(String languageCode) {
    final code = languageSubtag(languageCode);
    if (code.isEmpty) return 0;
    return _neuralVoiceSids[code] ?? (code == 'en' ? 6 : 0);
  }

  Future<void> setNeuralVoiceSid(String languageCode, int sid) async {
    final code = languageSubtag(languageCode);
    if (code.isEmpty) return;
    if (_neuralVoiceSids[code] == sid) return;
    _neuralVoiceSids[code] = sid;
    final prefs = _prefs;
    if (prefs != null) {
      await prefs.setString(_neuralVoiceSidsKey, jsonEncode(_neuralVoiceSids));
    }
    notifyListeners();
  }

  /// Selected cloud voice for [languageCode], or null if using bundled/system.
  String? selectedCloudVoiceFor(String languageCode) {
    final code = languageSubtag(languageCode);
    if (code.isEmpty) return null;
    return _cloudVoiceEntry(code)?.voice;
  }

  /// Full Google locale (e.g. "hi-IN") for the selected cloud voice.
  String? cloudVoiceLocaleFor(String languageCode) {
    final code = languageSubtag(languageCode);
    if (code.isEmpty) return null;
    return _cloudVoiceEntry(code)?.locale;
  }

  _CloudVoiceEntry? _cloudVoiceEntry(String code) {
    final raw = _cloudVoices[code];
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final voice = decoded['voice']?.toString();
        if (voice == null || voice.isEmpty) return null;
        return _CloudVoiceEntry(
          voice: voice,
          locale: decoded['locale']?.toString() ?? '',
        );
      }
    } catch (_) {
      // Backward compatible: legacy plain-string value is just the voice name.
    }
    return _CloudVoiceEntry(voice: raw, locale: '');
  }

  /// Whether the user has selected a cloud voice for [languageCode].
  bool isUsingCloudVoice(String languageCode) {
    return selectedCloudVoiceFor(languageCode) != null;
  }

  Future<void> setCloudVoiceFor(
    String languageCode,
    String voiceName, {
    String? locale,
  }) async {
    final code = languageSubtag(languageCode);
    if (code.isEmpty) return;
    final entry = _CloudVoiceEntry(voice: voiceName, locale: locale ?? '');
    final encoded = jsonEncode(entry.toJson());
    if (_cloudVoices[code] == encoded) return;
    _cloudVoices[code] = encoded;
    final prefs = _prefs;
    if (prefs != null) {
      await prefs.setString(_cloudVoicesKey, jsonEncode(_cloudVoices));
    }
    notifyListeners();
  }

  Future<void> clearCloudVoiceFor(String languageCode) async {
    final code = languageSubtag(languageCode);
    if (code.isEmpty) return;
    if (!_cloudVoices.containsKey(code)) return;
    _cloudVoices.remove(code);
    final prefs = _prefs;
    if (prefs != null) {
      await prefs.setString(_cloudVoicesKey, jsonEncode(_cloudVoices));
    }
    notifyListeners();
  }

  VoiceChoice? choiceFor(String languageCode) {
    final code = languageSubtag(languageCode);
    if (code.isEmpty) return null;
    return _choices[code];
  }

  Future<void> rememberVoiceChoice(
    String languageCode,
    VoiceChoice choice,
  ) async {
    final code = languageSubtag(languageCode);
    if (code.isEmpty) return;
    _choices[code] = choice;
    final prefs = _prefs;
    if (prefs != null) {
      final encoded = <String, dynamic>{
        for (final entry in _choices.entries) entry.key: entry.value.toJson(),
      };
      await prefs.setString(_voiceChoicesKey, jsonEncode(encoded));
    }
    notifyListeners();
  }

  bool isVoiceBannerDismissed(String languageCode) {
    final code = languageSubtag(languageCode);
    if (code.isEmpty) return false;
    return _dismissedBanners.contains(code);
  }

  Future<void> dismissVoiceBanner(String languageCode) async {
    final code = languageSubtag(languageCode);
    if (code.isEmpty || !_dismissedBanners.add(code)) return;
    final prefs = _prefs;
    if (prefs != null) {
      await prefs.setStringList(
        _dismissedBannersKey,
        _dismissedBanners.toList(),
      );
    }
    notifyListeners();
  }

  // ---- Pronunciation dictionary (word -> replacement spelling) ----

  /// Lower-case NFC-normalized key used for lookups (TTS engines are case-insensitive).
  static String _pronKey(String word) =>
      TextCleanup.nfc(word.trim()).toLowerCase();

  static final RegExp _pronTokenParts = RegExp(
    r'^([^\p{L}\p{M}\p{N}]*)([\p{L}\p{M}\p{N}]+)(.*)$',
    unicode: true,
    dotAll: true,
  );

  /// Immutable snapshot of the pronunciation dictionary.
  Map<String, String> get pronunciations =>
      Map<String, String>.unmodifiable(_pronunciations);

  /// Whether [word] has a pronunciation override.
  bool hasPronunciation(String word) =>
      _pronunciations.containsKey(_pronKey(word));

  /// Replacement spelling for [word], or [word] itself when unset.
  String pronunciationFor(String word) =>
      _pronunciations[_pronKey(word)] ?? word;

  /// Applies the dictionary to a whole utterance, replacing each whitespace
  /// token that has an entry. Combining marks (e.g. Tamil vowel signs/pulli)
  /// and surrounding punctuation are preserved.
  String applyPronunciations(String utterance) {
    if (_pronunciations.isEmpty) return utterance;
    return utterance.replaceAllMapped(
      RegExp(r'\S+'),
      (m) {
        final token = TextCleanup.nfc(m.group(0)!);
        final match = _pronTokenParts.firstMatch(token);
        if (match == null) return token;
        final leading = match.group(1)!;
        final core = match.group(2)!;
        final trailing = match.group(3)!;
        final replacement = _pronunciations[_pronKey(core)];
        if (replacement == null) return token;
        return '$leading$replacement$trailing';
      },
    );
  }

  Future<void> addPronunciation(String word, String replacement) async {
    final key = _pronKey(word);
    final value = replacement.trim();
    if (key.isEmpty || value.isEmpty) return;
    if (_pronunciations[key] == value) return;
    _pronunciations[key] = value;
    final prefs = _prefs;
    if (prefs != null) {
      await prefs.setString(_pronunciationsKey, jsonEncode(_pronunciations));
    }
    notifyListeners();
  }

  Future<void> removePronunciation(String word) async {
    final key = _pronKey(word);
    if (!_pronunciations.containsKey(key)) return;
    _pronunciations.remove(key);
    final prefs = _prefs;
    if (prefs != null) {
      await prefs.setString(_pronunciationsKey, jsonEncode(_pronunciations));
    }
    notifyListeners();
  }

  Future<void> clearPronunciations() async {
    if (_pronunciations.isEmpty) return;
    _pronunciations.clear();
    final prefs = _prefs;
    if (prefs != null) {
      await prefs.setString(_pronunciationsKey, jsonEncode(_pronunciations));
    }
    notifyListeners();
  }
}

/// A stored cloud voice selection: the Google voice name plus the full locale
/// (e.g. "hi-IN") needed for synthesis.
class _CloudVoiceEntry {
  const _CloudVoiceEntry({required this.voice, required this.locale});

  final String voice;
  final String locale;

  Map<String, dynamic> toJson() => {'voice': voice, 'locale': locale};
}
