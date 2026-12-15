/// Display names for language subtags. This is only a name lookup; the list
/// of available languages always comes from the device TTS engine at runtime.
class LanguageNames {
  const LanguageNames({required this.english, required this.native});

  final String english;
  final String native;

  String get display {
    if (native.isEmpty) return english;
    if (english.isEmpty || native.toLowerCase() == english.toLowerCase()) {
      return native;
    }
    return '$native ($english)';
  }
}

const Map<String, String> _languageAliases = {
  'iw': 'he',
  'in': 'id',
  'ji': 'yi',
  'tl': 'fil',
  'nb': 'no',
  'nn': 'no',
  'cmn': 'zh',
  'yue': 'zh',
  'chi': 'zh',
  'zho': 'zh',
  'eng': 'en',
  'tam': 'ta',
  'hin': 'hi',
  'ben': 'bn',
  'tel': 'te',
  'mar': 'mr',
  'guj': 'gu',
  'kan': 'kn',
  'mal': 'ml',
  'pan': 'pa',
  'ori': 'or',
  'urd': 'ur',
  'arb': 'ar',
  'fra': 'fr',
  'fre': 'fr',
  'deu': 'de',
  'ger': 'de',
  'spa': 'es',
  'ita': 'it',
  'por': 'pt',
  'rus': 'ru',
  'jpn': 'ja',
  'kor': 'ko',
  'vie': 'vi',
  'tha': 'th',
  'tur': 'tr',
  'pol': 'pl',
  'nld': 'nl',
  'dut': 'nl',
  'swe': 'sv',
  'dan': 'da',
  'nor': 'no',
  'fin': 'fi',
  'ces': 'cs',
  'cze': 'cs',
  'slk': 'sk',
  'slo': 'sk',
  'slv': 'sl',
  'hrv': 'hr',
  'srp': 'sr',
  'bul': 'bg',
  'ell': 'el',
  'gre': 'el',
  'heb': 'he',
  'ind': 'id',
  'msa': 'ms',
  'may': 'ms',
};

const Map<String, LanguageNames> kLanguageNames = {
  'af': LanguageNames(english: 'Afrikaans', native: 'Afrikaans'),
  'am': LanguageNames(english: 'Amharic', native: 'አማርኛ'),
  'ar': LanguageNames(english: 'Arabic', native: 'العربية'),
  'as': LanguageNames(english: 'Assamese', native: 'অসমীয়া'),
  'az': LanguageNames(english: 'Azerbaijani', native: 'Azərbaycan dili'),
  'be': LanguageNames(english: 'Belarusian', native: 'Беларуская'),
  'bg': LanguageNames(english: 'Bulgarian', native: 'Български'),
  'bn': LanguageNames(english: 'Bengali', native: 'বাংলা'),
  'bs': LanguageNames(english: 'Bosnian', native: 'Bosanski'),
  'ca': LanguageNames(english: 'Catalan', native: 'Català'),
  'cs': LanguageNames(english: 'Czech', native: 'Čeština'),
  'cy': LanguageNames(english: 'Welsh', native: 'Cymraeg'),
  'da': LanguageNames(english: 'Danish', native: 'Dansk'),
  'de': LanguageNames(english: 'German', native: 'Deutsch'),
  'el': LanguageNames(english: 'Greek', native: 'Ελληνικά'),
  'en': LanguageNames(english: 'English', native: 'English'),
  'es': LanguageNames(english: 'Spanish', native: 'Español'),
  'et': LanguageNames(english: 'Estonian', native: 'Eesti'),
  'eu': LanguageNames(english: 'Basque', native: 'Euskara'),
  'fa': LanguageNames(english: 'Persian', native: 'فارسی'),
  'fi': LanguageNames(english: 'Finnish', native: 'Suomi'),
  'fil': LanguageNames(english: 'Filipino', native: 'Filipino'),
  'fr': LanguageNames(english: 'French', native: 'Français'),
  'gl': LanguageNames(english: 'Galician', native: 'Galego'),
  'gu': LanguageNames(english: 'Gujarati', native: 'ગુજરાતી'),
  'ha': LanguageNames(english: 'Hausa', native: 'Hausa'),
  'he': LanguageNames(english: 'Hebrew', native: 'עברית'),
  'hi': LanguageNames(english: 'Hindi', native: 'हिन्दी'),
  'hr': LanguageNames(english: 'Croatian', native: 'Hrvatski'),
  'hu': LanguageNames(english: 'Hungarian', native: 'Magyar'),
  'hy': LanguageNames(english: 'Armenian', native: 'Հայերեն'),
  'id': LanguageNames(english: 'Indonesian', native: 'Bahasa Indonesia'),
  'ig': LanguageNames(english: 'Igbo', native: 'Igbo'),
  'is': LanguageNames(english: 'Icelandic', native: 'Íslenska'),
  'it': LanguageNames(english: 'Italian', native: 'Italiano'),
  'ja': LanguageNames(english: 'Japanese', native: '日本語'),
  'jv': LanguageNames(english: 'Javanese', native: 'Basa Jawa'),
  'ka': LanguageNames(english: 'Georgian', native: 'ქართული'),
  'kk': LanguageNames(english: 'Kazakh', native: 'Қазақ тілі'),
  'km': LanguageNames(english: 'Khmer', native: 'ខ្មែរ'),
  'kn': LanguageNames(english: 'Kannada', native: 'ಕನ್ನಡ'),
  'ko': LanguageNames(english: 'Korean', native: '한국어'),
  'ku': LanguageNames(english: 'Kurdish', native: 'Kurdî'),
  'ky': LanguageNames(english: 'Kyrgyz', native: 'Кыргызча'),
  'lo': LanguageNames(english: 'Lao', native: 'ລາວ'),
  'lt': LanguageNames(english: 'Lithuanian', native: 'Lietuvių'),
  'lv': LanguageNames(english: 'Latvian', native: 'Latviešu'),
  'mg': LanguageNames(english: 'Malagasy', native: 'Malagasy'),
  'mk': LanguageNames(english: 'Macedonian', native: 'Македонски'),
  'ml': LanguageNames(english: 'Malayalam', native: 'മലയാളം'),
  'mn': LanguageNames(english: 'Mongolian', native: 'Монгол'),
  'mr': LanguageNames(english: 'Marathi', native: 'मराठी'),
  'ms': LanguageNames(english: 'Malay', native: 'Bahasa Melayu'),
  'my': LanguageNames(english: 'Burmese', native: 'မြန်မာ'),
  'ne': LanguageNames(english: 'Nepali', native: 'नेपाली'),
  'nl': LanguageNames(english: 'Dutch', native: 'Nederlands'),
  'no': LanguageNames(english: 'Norwegian', native: 'Norsk'),
  'or': LanguageNames(english: 'Odia', native: 'ଓଡ଼ିଆ'),
  'pa': LanguageNames(english: 'Punjabi', native: 'ਪੰਜਾਬੀ'),
  'pl': LanguageNames(english: 'Polish', native: 'Polski'),
  'pt': LanguageNames(english: 'Portuguese', native: 'Português'),
  'ro': LanguageNames(english: 'Romanian', native: 'Română'),
  'ru': LanguageNames(english: 'Russian', native: 'Русский'),
  'si': LanguageNames(english: 'Sinhala', native: 'සිංහල'),
  'sk': LanguageNames(english: 'Slovak', native: 'Slovenčina'),
  'sl': LanguageNames(english: 'Slovenian', native: 'Slovenščina'),
  'sq': LanguageNames(english: 'Albanian', native: 'Shqip'),
  'sr': LanguageNames(english: 'Serbian', native: 'Српски'),
  'sv': LanguageNames(english: 'Swedish', native: 'Svenska'),
  'sw': LanguageNames(english: 'Swahili', native: 'Kiswahili'),
  'ta': LanguageNames(english: 'Tamil', native: 'தமிழ்'),
  'te': LanguageNames(english: 'Telugu', native: 'తెలుగు'),
  'th': LanguageNames(english: 'Thai', native: 'ไทย'),
  'tr': LanguageNames(english: 'Turkish', native: 'Türkçe'),
  'uk': LanguageNames(english: 'Ukrainian', native: 'Українська'),
  'ur': LanguageNames(english: 'Urdu', native: 'اردو'),
  'uz': LanguageNames(english: 'Uzbek', native: 'Oʻzbekcha'),
  'vi': LanguageNames(english: 'Vietnamese', native: 'Tiếng Việt'),
  'yi': LanguageNames(english: 'Yiddish', native: 'ייִדיש'),
  'yo': LanguageNames(english: 'Yoruba', native: 'Yorùbá'),
  'zh': LanguageNames(english: 'Chinese', native: '中文'),
  'zu': LanguageNames(english: 'Zulu', native: 'isiZulu'),
};

String languageSubtag(String locale) {
  final cleaned = locale.trim().replaceAll('-', '_');
  if (cleaned.isEmpty) return '';
  var base = cleaned.split('_').first.toLowerCase();
  if (base.isEmpty) return '';
  base = _languageAliases[base] ?? base;
  return base;
}

LanguageNames languageNamesFor(String subtag) {
  final base = languageSubtag(subtag);
  final found = kLanguageNames[base];
  if (found != null) return found;
  if (base.isEmpty) {
    return const LanguageNames(english: 'Unknown', native: '');
  }
  final capitalised = base[0].toUpperCase() + base.substring(1);
  return LanguageNames(english: capitalised, native: capitalised);
}

/// Normalizes a locale tag to `ll_RR` form (e.g. `en-US` -> `en_US`).
String normalizeLocale(String raw) {
  final cleaned = raw.trim().replaceAll('-', '_');
  if (cleaned.isEmpty) return '';
  final parts = cleaned.split('_').where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '';
  final language = parts.first.toLowerCase();
  final rest = parts.skip(1).map((p) => p.toUpperCase());
  return [language, ...rest].join('_');
}

/// Human-readable locale tag using dashes.
String formatLocaleTag(String locale) =>
    normalizeLocale(locale).replaceAll('_', '-');
