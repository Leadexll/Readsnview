import 'language_detector.dart';
import 'language_names.dart';

/// One voice reported by the device Text-to-Speech engine.
class TtsVoice {
  const TtsVoice({
    required this.name,
    required this.locale,
    required this.raw,
    required this.isNetwork,
  });

  final String name;

  /// Normalized locale tag, e.g. `en_US`.
  final String locale;
  final Map<String, String> raw;
  final bool isNetwork;

  String get baseLanguage => languageSubtag(locale);

  String get localeTag => formatLocaleTag(locale);

  Map<String, String> toSetVoiceMap() {
    final map = Map<String, String>.from(raw);
    if ((map['name'] ?? '').isEmpty) map['name'] = name;
    final rawLocale = map['locale'];
    if (rawLocale == null || rawLocale.isEmpty) {
      if (locale.isNotEmpty) map['locale'] = locale.replaceAll('_', '-');
    } else {
      map['locale'] = rawLocale.replaceAll('_', '-');
    }
    return map;
  }
}

/// A language and the voices the engine reports for it. A language is
/// considered installed when the engine reports at least one voice.
class TtsLanguage {
  TtsLanguage({
    required this.code,
    required Iterable<String> locales,
    required Iterable<TtsVoice> voices,
  })  : locales = List<String>.unmodifiable(locales),
        voices = List<TtsVoice>.unmodifiable(voices);

  final String code;
  final List<String> locales;
  final List<TtsVoice> voices;

  LanguageNames get names => languageNamesFor(code);
  String get nativeName => names.native;
  String get englishName => names.english;
  String get displayName => names.display;

  bool get installed => voices.isNotEmpty;
  bool get hasLocalVoice => voices.any((voice) => !voice.isNetwork);

  /// Prefers on-device voices so reading keeps working offline.
  TtsVoice? get preferredVoice {
    for (final voice in voices) {
      if (!voice.isNetwork) return voice;
    }
    return voices.isEmpty ? null : voices.first;
  }

  String get defaultLocale {
    final preferred = preferredVoice;
    if (preferred != null && preferred.locale.isNotEmpty) {
      return preferred.localeTag;
    }
    for (final locale in locales) {
      final formatted = formatLocaleTag(locale);
      if (formatted.isNotEmpty) return formatted;
    }
    return code;
  }

  TtsVoice? voiceByName(String name) {
    for (final voice in voices) {
      if (voice.name == name) return voice;
    }
    return null;
  }
}

/// A snapshot of the languages and voices exposed by the system engine.
class TtsCatalog {
  const TtsCatalog({required this.languages});

  static const TtsCatalog empty = TtsCatalog(languages: <TtsLanguage>[]);

  final List<TtsLanguage> languages;

  TtsLanguage? languageForCode(String code) {
    final base = languageSubtag(code);
    if (base.isEmpty) return null;
    for (final language in languages) {
      if (language.code == base) return language;
    }
    return null;
  }

  TtsLanguage? resolve(DetectedLanguage detected) =>
      languageForCode(detected.code);

  static TtsCatalog fromEngine(
    List<dynamic> rawLanguages,
    List<dynamic> rawVoices,
  ) {
    final localesByCode = <String, Set<String>>{};

    void addLocale(String rawLocale) {
      final normalized = normalizeLocale(rawLocale);
      if (normalized.isEmpty) return;
      final code = languageSubtag(normalized);
      if (code.isEmpty) return;
      localesByCode.putIfAbsent(code, () => <String>{}).add(normalized);
    }

    for (final raw in rawLanguages) {
      if (raw is String) {
        addLocale(raw);
      } else if (raw is Map) {
        final locale = raw['locale'] ?? raw['language'] ?? raw['tag'] ?? '';
        addLocale('$locale');
      }
    }

    final voicesByCode = <String, List<TtsVoice>>{};
    var fallbackIndex = 0;
    for (final raw in rawVoices) {
      if (raw is! Map) continue;
      final stringMap = <String, String>{};
      raw.forEach((key, value) {
        stringMap['$key'] = '$value';
      });

      var name = stringMap['name'] ?? '';
      var localeRaw = stringMap['locale'] ?? stringMap['language'] ?? '';
      if (localeRaw.isEmpty) localeRaw = _localeFromName(name);
      final normalized = normalizeLocale(localeRaw);
      final code = languageSubtag(normalized);
      if (code.isEmpty) continue;

      fallbackIndex++;
      if (name.isEmpty) {
        final id = stringMap['id'] ?? '';
        name = id.isNotEmpty ? id : 'Voice $fallbackIndex';
      }

      final network = _isTruthy(raw['network_required']) ||
          _isTruthy(raw['isNetworkConnectionRequired']) ||
          _isTruthy(raw['networkConnectionRequired']) ||
          name.toLowerCase().contains('network');

      final voice = TtsVoice(
        name: name,
        locale: normalized,
        raw: stringMap,
        isNetwork: network,
      );
      voicesByCode.putIfAbsent(code, () => <TtsVoice>[]).add(voice);
      addLocale(normalized);
    }

    final languages = <TtsLanguage>[];
    final codes = <String>{...localesByCode.keys, ...voicesByCode.keys};
    for (final code in codes) {
      final locales = (localesByCode[code] ?? <String>{}).toList()..sort();
      final voices = (voicesByCode[code] ?? <TtsVoice>[]).toList()
        ..sort(_compareVoices);
      languages.add(
        TtsLanguage(code: code, locales: locales, voices: voices),
      );
    }
    languages.sort((a, b) {
      final byName =
          a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
      if (byName != 0) return byName;
      return a.code.compareTo(b.code);
    });

    return TtsCatalog(languages: List<TtsLanguage>.unmodifiable(languages));
  }

  static int _compareVoices(TtsVoice a, TtsVoice b) {
    final aNetwork = a.isNetwork ? 1 : 0;
    final bNetwork = b.isNetwork ? 1 : 0;
    if (aNetwork != bNetwork) return aNetwork.compareTo(bNetwork);
    final byLocale = a.locale.compareTo(b.locale);
    if (byLocale != 0) return byLocale;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  static bool _isTruthy(Object? value) {
    if (value == true) return true;
    if (value is num) return value != 0;
    if (value is String) {
      final lower = value.toLowerCase();
      return lower == 'true' || lower == '1' || lower == 'yes';
    }
    return false;
  }

  static String _localeFromName(String name) {
    final locale = RegExp(
      r'^([a-zA-Z]{2,3})[_-]([a-zA-Z]{2,4}|\d{3})(?:$|[_-])',
    ).firstMatch(name);
    if (locale != null) {
      return '${locale.group(1)}_${locale.group(2)}';
    }
    final language = RegExp(r'^([a-zA-Z]{2,3})(?:$|[_-])').firstMatch(name);
    return language?.group(1) ?? '';
  }
}
