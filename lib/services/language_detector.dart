import 'language_names.dart';

/// A language guessed from the writing system used in a piece of text.
class DetectedLanguage {
  const DetectedLanguage({
    required this.code,
    required this.candidates,
    required this.script,
    required this.confidence,
  });

  /// Primary suggested language subtag (e.g. `ta`, `hi`, `en`).
  final String code;

  /// Candidate language subtags in preference order.
  final List<String> candidates;

  /// Detected Unicode script name (e.g. `Tamil`, `Latin`, `Devanagari`).
  final String script;

  /// Share of letters belonging to the dominant script (0.0 - 1.0).
  final double confidence;

  LanguageNames get names => languageNamesFor(code);

  String get displayName => names.display;
}

/// Detects the likely language of extracted PDF text using Unicode script
/// coverage and light-weight heuristics for scripts shared by many languages.
class LanguageDetector {
  const LanguageDetector._();

  static const int _maxSampleChars = 12000;

  static DetectedLanguage? detect(String text) {
    final sample = text.length > _maxSampleChars
        ? text.substring(0, _maxSampleChars)
        : text;
    if (sample.trim().isEmpty) return null;

    final counts = <String, int>{};
    var total = 0;
    for (final rune in sample.runes) {
      final script = _scriptFor(rune);
      if (script == null) continue;
      final key = (script == 'Hiragana' || script == 'Katakana')
          ? 'Kana'
          : script;
      counts[key] = (counts[key] ?? 0) + 1;
      total++;
    }
    if (total == 0) return null;

    var dominant = '';
    var dominantCount = 0;
    for (final entry in counts.entries) {
      if (entry.value > dominantCount) {
        dominant = entry.key;
        dominantCount = entry.value;
      }
    }
    if (dominant.isEmpty) return null;

    // Han characters can mean Chinese or Japanese. Kana nudges it to Japanese.
    if (dominant == 'Han' || dominant == 'Kana') {
      final han = counts['Han'] ?? 0;
      final kana = counts['Kana'] ?? 0;
      final cjk = han + kana;
      if (cjk >= dominantCount) {
        dominantCount = cjk;
        dominant = (kana > 0 && (han == 0 || kana / cjk >= 0.05))
            ? 'Japanese'
            : 'Chinese';
      }
    }

    final candidates = _candidatesFor(dominant, sample);
    if (candidates.isEmpty) return null;
    return DetectedLanguage(
      code: candidates.first,
      candidates: candidates,
      script: _scriptLabel(dominant),
      confidence: total == 0 ? 0 : dominantCount / total,
    );
  }

  static String _scriptLabel(String internal) {
    switch (internal) {
      case 'Japanese':
        return 'Han + Kana';
      case 'Chinese':
        return 'Han';
      default:
        return internal;
    }
  }

  static List<String> _candidatesFor(String script, String sample) {
    switch (script) {
      case 'Tamil':
        return const ['ta'];
      case 'Devanagari':
        return _devanagariCandidates(sample);
      case 'Bengali':
        return const ['bn'];
      case 'Gurmukhi':
        return const ['pa'];
      case 'Gujarati':
        return const ['gu'];
      case 'Oriya':
        return const ['or'];
      case 'Telugu':
        return const ['te'];
      case 'Kannada':
        return const ['kn'];
      case 'Malayalam':
        return const ['ml'];
      case 'Sinhala':
        return const ['si'];
      case 'Arabic':
        return _arabicCandidates(sample);
      case 'Hebrew':
        return const ['he'];
      case 'Cyrillic':
        return _cyrillicCandidates(sample);
      case 'Greek':
        return const ['el'];
      case 'Armenian':
        return const ['hy'];
      case 'Georgian':
        return const ['ka'];
      case 'Thai':
        return const ['th'];
      case 'Lao':
        return const ['lo'];
      case 'Khmer':
        return const ['km'];
      case 'Myanmar':
        return const ['my'];
      case 'Ethiopic':
        return const ['am'];
      case 'Hangul':
        return const ['ko'];
      case 'Japanese':
        return const ['ja'];
      case 'Chinese':
        return const ['zh'];
      case 'Latin':
        return _latinCandidates(sample);
      default:
        return const [];
    }
  }

  static String? _scriptFor(int rune) {
    if (_inRange(rune, 0x0041, 0x005A) ||
        _inRange(rune, 0x0061, 0x007A) ||
        _inRange(rune, 0x00C0, 0x024F) ||
        _inRange(rune, 0x1E00, 0x1EFF) ||
        _inRange(rune, 0x2C60, 0x2C7F) ||
        _inRange(rune, 0xA720, 0xA7FF) ||
        _inRange(rune, 0xFB00, 0xFB06)) {
      return 'Latin';
    }
    if (_inRange(rune, 0x0370, 0x03FF) || _inRange(rune, 0x1F00, 0x1FFF)) {
      return 'Greek';
    }
    if (_inRange(rune, 0x0400, 0x052F) ||
        _inRange(rune, 0x2DE0, 0x2DFF) ||
        _inRange(rune, 0xA640, 0xA69F) ||
        _inRange(rune, 0x1C80, 0x1C8F)) {
      return 'Cyrillic';
    }
    if (_inRange(rune, 0x0530, 0x058F)) return 'Armenian';
    if (_inRange(rune, 0x0590, 0x05FF)) return 'Hebrew';
    if (_inRange(rune, 0x0600, 0x06FF) ||
        _inRange(rune, 0x0750, 0x077F) ||
        _inRange(rune, 0x08A0, 0x08FF) ||
        _inRange(rune, 0xFB50, 0xFDFF) ||
        _inRange(rune, 0xFE70, 0xFEFF) ||
        _inRange(rune, 0x1EE00, 0x1EEFF)) {
      return 'Arabic';
    }
    if (_inRange(rune, 0x0900, 0x097F) || _inRange(rune, 0xA8E0, 0xA8FF)) {
      return 'Devanagari';
    }
    if (_inRange(rune, 0x0980, 0x09FF)) return 'Bengali';
    if (_inRange(rune, 0x0A00, 0x0A7F)) return 'Gurmukhi';
    if (_inRange(rune, 0x0A80, 0x0AFF)) return 'Gujarati';
    if (_inRange(rune, 0x0B00, 0x0B7F)) return 'Oriya';
    if (_inRange(rune, 0x0B80, 0x0BFF)) return 'Tamil';
    if (_inRange(rune, 0x0C00, 0x0C7F)) return 'Telugu';
    if (_inRange(rune, 0x0C80, 0x0CFF)) return 'Kannada';
    if (_inRange(rune, 0x0D00, 0x0D7F)) return 'Malayalam';
    if (_inRange(rune, 0x0D80, 0x0DFF)) return 'Sinhala';
    if (_inRange(rune, 0x0E00, 0x0E7F)) return 'Thai';
    if (_inRange(rune, 0x0E80, 0x0EFF)) return 'Lao';
    if (_inRange(rune, 0x0F00, 0x0FFF)) return 'Tibetan';
    if (_inRange(rune, 0x1000, 0x109F) ||
        _inRange(rune, 0xA9E0, 0xA9FF) ||
        _inRange(rune, 0xAA60, 0xAA7F)) {
      return 'Myanmar';
    }
    if (_inRange(rune, 0x10A0, 0x10FF) ||
        _inRange(rune, 0x1C90, 0x1CBF) ||
        _inRange(rune, 0x2D00, 0x2D2F)) {
      return 'Georgian';
    }
    if (_inRange(rune, 0x1100, 0x11FF) ||
        _inRange(rune, 0x3130, 0x318F) ||
        _inRange(rune, 0xAC00, 0xD7AF)) {
      return 'Hangul';
    }
    if (_inRange(rune, 0x1200, 0x139F) ||
        _inRange(rune, 0x2D80, 0x2DDF) ||
        _inRange(rune, 0xAB00, 0xAB2F)) {
      return 'Ethiopic';
    }
    if (_inRange(rune, 0x1780, 0x17FF) || _inRange(rune, 0x19E0, 0x19FF)) {
      return 'Khmer';
    }
    if (_inRange(rune, 0x3040, 0x309F)) return 'Hiragana';
    if (_inRange(rune, 0x30A0, 0x30FF) ||
        _inRange(rune, 0x31F0, 0x31FF) ||
        _inRange(rune, 0xFF66, 0xFF9D)) {
      return 'Katakana';
    }
    if (_inRange(rune, 0x3400, 0x4DBF) ||
        _inRange(rune, 0x4E00, 0x9FFF) ||
        _inRange(rune, 0xF900, 0xFAFF) ||
        _inRange(rune, 0x20000, 0x2FA1F)) {
      return 'Han';
    }
    return null;
  }

  static bool _inRange(int value, int start, int end) =>
      value >= start && value <= end;

  static List<String> _devanagariCandidates(String sample) {
    final cleaned = sample
        .replaceAll('।', ' ')
        .replaceAll('॥', ' ')
        .replaceAll('ऽ', ' ');
    final tokens = cleaned
        .split(RegExp('[^\u0900-\u097F]+'))
        .where((token) => token.isNotEmpty)
        .toList();
    int score(Set<String> words) {
      var count = 0;
      for (final token in tokens) {
        if (words.contains(token)) count++;
      }
      return count;
    }

    const hiWords = {
      'है', 'हैं', 'और', 'में', 'का', 'की', 'के', 'हो', 'नहीं', 'यह', 'वह', // ignore: unnecessary_const
    };
    const mrWords = {
      'आहे', 'आहेत', 'आणि', 'मी', 'तू', 'त्यां', 'नाही', 'होते', 'याचा', 'यांचा',
    };
    const neWords = {
      'छ', 'छन्', 'हो', 'गर्न', 'मा', 'र', 'यो', 'त्यो', 'पनि', 'लाई',
    };
    final hi = score(hiWords);
    final mr = score(mrWords);
    final ne = score(neWords);
    if (mr > hi && mr >= ne) return const ['mr', 'hi', 'ne'];
    if (ne > hi && ne > mr) return const ['ne', 'hi', 'mr'];
    return const ['hi', 'mr', 'ne'];
  }

  static List<String> _arabicCandidates(String sample) {
    if (_containsAny(sample, const ['ٹ', 'ڈ', 'ڑ', 'ں', 'ے', 'ۓ'])) {
      return const ['ur', 'ar', 'fa'];
    }
    if (_containsAny(sample, const ['پ', 'چ', 'ژ', 'گ', 'ک', 'ی'])) {
      return const ['fa', 'ar', 'ur'];
    }
    return const ['ar', 'fa', 'ur'];
  }

  static List<String> _cyrillicCandidates(String sample) {
    if (_containsAny(sample, const ['і', 'ї', 'є', 'ґ', 'І', 'Ї', 'Є', 'Ґ'])) {
      return const ['uk', 'ru', 'bg'];
    }
    if (_containsAny(sample, const ['ў', 'Ў'])) return const ['be', 'ru', 'uk'];
    if (_containsAny(sample, const ['ђ', 'ћ', 'џ', 'љ', 'њ', 'Ђ', 'Ћ', 'Џ', 'Љ', 'Њ'])) {
      return const ['sr', 'ru', 'bg'];
    }
    if (_containsAny(sample, const ['ѓ', 'ќ', 'ѕ', 'Ѓ', 'Ќ', 'Ѕ'])) {
      return const ['mk', 'ru', 'bg'];
    }
    return const ['ru', 'uk', 'bg'];
  }

  static List<String> _latinCandidates(String sample) {
    final lower = sample.toLowerCase();
    final tokens = RegExp(r"[a-zà-öø-ÿā-žąćęłńóśźżșțğış]+")
        .allMatches(lower)
        .map((m) => m.group(0)!)
        .toList();
    final scores = <String, int>{};
    for (final entry in _latinStopwords.entries) {
      for (final token in tokens) {
        if (entry.value.contains(token)) {
          scores[entry.key] = (scores[entry.key] ?? 0) + 1;
        }
      }
    }

    void add(String code, int points) {
      scores[code] = (scores[code] ?? 0) + points;
    }

    // Distinctive letters are strong hints.
    if (RegExp(r'[đơưă]').hasMatch(lower) ||
        RegExp(r'[ạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ]')
            .hasMatch(lower)) {
      add('vi', 6);
    }
    if (RegExp(r'[ğış]').hasMatch(lower)) add('tr', 4);
    if (RegExp(r'[łąńśźż]').hasMatch(lower)) add('pl', 4);
    if (RegExp(r'[řěů]').hasMatch(lower)) add('cs', 4);
    if (RegExp(r'[ľĺŕ]').hasMatch(lower)) add('sk', 4);
    if (RegExp(r'[őű]').hasMatch(lower)) add('hu', 4);
    if (RegExp(r'[șț]').hasMatch(lower)) add('ro', 4);
    if (RegExp(r'[ãõ]').hasMatch(lower)) add('pt', 3);
    if (RegExp(r'[ñ¿¡]').hasMatch(lower)) add('es', 3);
    if (lower.contains('ß')) add('de', 3);
    if (lower.contains('œ')) add('fr', 3);
    if (lower.contains('å') || lower.contains('æ') || lower.contains('ø')) {
      add('da', 1);
      add('no', 1);
      add('sv', 1);
    }

    if (scores.isEmpty) return const ['en'];
    final sorted = scores.entries.toList()
      ..sort((a, b) {
        final cmp = b.value.compareTo(a.value);
        return cmp != 0 ? cmp : a.key.compareTo(b.key);
      });
    final result = <String>[];
    for (final entry in sorted) {
      if (entry.value <= 0) continue;
      result.add(entry.key);
      if (result.length == 3) break;
    }
    if (result.isEmpty) return const ['en'];
    if (!result.contains('en')) result.add('en');
    return result;
  }

  static bool _containsAny(String sample, List<String> needles) {
    for (final needle in needles) {
      if (sample.contains(needle)) return true;
    }
    return false;
  }

  static const Map<String, Set<String>> _latinStopwords = {
    'en': {
      'the', 'and', 'of', 'to', 'in', 'is', 'for', 'that', 'with', 'this',
      'from', 'are', 'was', 'were', 'have', 'has', 'not', 'but', 'you',
      'your', 'their', 'they', 'will', 'would', 'can', 'read', 'which',
    },
    'es': {
      'el', 'la', 'de', 'que', 'y', 'en', 'los', 'las', 'una', 'por',
      'para', 'con', 'del', 'se', 'su', 'es', 'son', 'como', 'más', 'pero',
    },
    'fr': {
      'le', 'la', 'les', 'des', 'une', 'est', 'dans', 'pour', 'que', 'qui',
      'pas', 'vous', 'nous', 'avec', 'sur', 'sont', 'mais', 'plus', 'du',
    },
    'de': {
      'der', 'die', 'das', 'und', 'ist', 'nicht', 'mit', 'ein', 'eine',
      'den', 'von', 'zu', 'sich', 'auf', 'für', 'ich', 'auch', 'werden',
    },
    'pt': {
      'o', 'a', 'os', 'as', 'de', 'que', 'e', 'do', 'da', 'em', 'para',
      'com', 'uma', 'um', 'não', 'por', 'seu', 'sua', 'são', 'mais',
    },
    'it': {
      'il', 'lo', 'la', 'i', 'gli', 'le', 'di', 'che', 'e', 'per', 'una',
      'un', 'con', 'del', 'sono', 'non', 'più', 'nel', 'alla', 'come',
    },
    'nl': {
      'de', 'het', 'een', 'en', 'van', 'is', 'dat', 'op', 'te', 'voor',
      'met', 'niet', 'zijn', 'aan', 'ook', 'maar', 'bij', 'uit', 'worden',
    },
    'id': {
      'yang', 'dan', 'di', 'ke', 'dari', 'ini', 'itu', 'untuk', 'dengan',
      'tidak', 'akan', 'pada', 'adalah', 'dalam', 'atau', 'juga', 'sudah',
    },
    'ms': {
      'yang', 'dan', 'di', 'ke', 'dari', 'ini', 'itu', 'untuk', 'dengan',
      'tidak', 'akan', 'pada', 'adalah', 'dalam', 'atau', 'juga', 'sudah',
    },
    'vi': {
      'và', 'của', 'là', 'có', 'không', 'được', 'trong', 'cho', 'một',
      'những', 'các', 'người', 'để', 'với', 'này', 'khi', 'đã', 'thì',
    },
    'tr': {
      'bir', 've', 'bu', 'için', 'ile', 'de', 'da', 'çok', 'daha', 'olarak',
      'gibi', 'olan', 'değil', 'var', 'ama', 'ne', 'kadar', 'sonra',
    },
    'pl': {
      'nie', 'się', 'jest', 'oraz', 'dla', 'jak', 'ale', 'tak', 'przez',
      'jego', 'które', 'tym', 'tylko', 'przy', 'może', 'być', 'już',
    },
    'sv': {
      'och', 'att', 'det', 'som', 'en', 'på', 'är', 'av', 'för', 'med',
      'till', 'den', 'inte', 'om', 'ett', 'han', 'men', 'var', 'har',
    },
    'da': {
      'og', 'at', 'det', 'som', 'en', 'på', 'er', 'af', 'for', 'med',
      'til', 'den', 'ikke', 'om', 'et', 'han', 'men', 'var', 'har',
    },
    'no': {
      'og', 'at', 'det', 'som', 'en', 'på', 'er', 'av', 'for', 'med',
      'til', 'den', 'ikke', 'om', 'et', 'han', 'men', 'var', 'har',
    },
    'fi': {
      'ja', 'on', 'ei', 'se', 'että', 'oli', 'kun', 'myös', 'mutta', 'tai',
      'ovat', 'ole', 'hän', 'sen', 'kanssa', 'joka', 'nyt', 'vain',
    },
    'cs': {
      'a', 'se', 'na', 'je', 'že', 'to', 'v', 'z', 'do', 'pro', 's', 'jak',
      'ale', 'by', 'které', 'není', 'jsou', 'byl', 'být', 'také',
    },
    'ro': {
      'și', 'în', 'de', 'la', 'cu', 'pe', 'este', 'nu', 'un', 'o', 'din',
      'pentru', 'care', 'mai', 'dar', 'sunt', 'fi', 'sa', 'ce',
    },
    'hu': {
      'a', 'az', 'és', 'hogy', 'nem', 'is', 'egy', 'van', 'csak', 'már',
      'mint', 'még', 'el', 'meg', 'ha', 'de', 'azt', 'ez', 'volt',
    },
    'ca': {
      'el', 'la', 'els', 'les', 'de', 'que', 'i', 'en', 'amb', 'per',
      'una', 'un', 'del', 'és', 'no', 'més', 'són', 'com', 'aquest',
    },
  };
}
