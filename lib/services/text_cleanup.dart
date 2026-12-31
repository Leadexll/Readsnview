import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// Cleans up extracted document text before it is tokenized or sent to TTS.
///
/// Handles:
///  - Unicode NFC normalization (combines base Tamil letters with their vowel
///    signs, so text rendered as decomposed sequences synthesizes correctly).
///  - Junk navigation phrases ("Skip to content", "Menu", cookie banners…)
///    that HTML-to-text extraction commonly leaves in.
///  - Repeated whitespace collapse.
class TextCleanup {
  const TextCleanup._();

  /// Phrases that commonly leak into extracted text from web pages / ebooks
  /// and should not be read aloud. Matched case-insensitively as whole
  /// phrases (any surrounding text is preserved).
  static const List<String> junkPhrases = <String>[
    'skip to content',
    'skip navigation',
    'skip to main content',
    'menu',
    'home',
    'sign in',
    'log in',
    'accept cookies',
    'cookie settings',
    'privacy policy',
    'terms of service',
    'subscribe now',
    'table of contents',
    'share this post',
    'back to top',
    'loading',
  ];

  static final RegExp _repeatedSpace = RegExp(r'[ \t\u00A0\u2000-\u200A\u202F]+');
  static final RegExp _lineEnding = RegExp(r'[\r\n]+');
  static final RegExp _leadingJunk = RegExp(r'^(?:[\*\-•>]+[ \t]*)+');
  static final RegExp _bracketJunk = RegExp(
      r'\[(?:edit|citation needed|who?|where?|when?|dubious|dead link|cn)\]',
      caseSensitive: false);

  /// Normalize to NFC, collapse whitespace, and strip junk phrases.
  static String clean(String input) {
    if (input.isEmpty) return input;
    var text = unorm.nfc(input);
    text = text.replaceAll(_lineEnding, ' ');
    text = text.replaceAll(_repeatedSpace, ' ');
    text = text.replaceAll(_bracketJunk, '');
    text = text.replaceAll(_leadingJunk, '');
    for (final phrase in junkPhrases) {
      text = _removePhrase(text, phrase);
    }
    // Phrase removal can leave doubled spaces; collapse once more.
    text = text.replaceAll(_repeatedSpace, ' ');
    return text.trim();
  }

  /// NFC-normalize only (used where whitespace must be preserved, e.g. PDF
  /// word extraction where character offsets matter).
  static String nfc(String input) => unorm.nfc(input);

  /// Removes a case-insensitive phrase that appears as a standalone token or
  /// surrounded by whitespace, leaving surrounding words joined cleanly.
  static String _removePhrase(String text, String phrase) {
    final escaped = RegExp.escape(phrase);
    final regex = RegExp(
      '(^|[\\s,;:\\-])($escaped)(?=[\\s,;:\\.!?\\-]|\$)',
      caseSensitive: false,
    );
    return text.replaceAllMapped(regex, (m) {
      final lead = m.group(1) ?? '';
      return lead.isEmpty ? ' ' : lead;
    });
  }
}

/// Statistics used to decide whether a text snippet looks like Tamil and
/// whether it is likely to have been mangled by bad text extraction (which
/// would warrant OCR).
class TamilTextHeuristics {
  const TamilTextHeuristics._();

  /// Tamil vowel signs that must attach to a base consonant. When these appear
  /// on their own (isolated) it usually means glyph extraction/reordering
  /// broke the text.
  static const Set<int> _loneVowelSigns = <int>{
    0x0BBE, // ா
    0x0BC6, // ெ
    0x0BC7, // ே
    0x0BC8, // ை
    0x0BCA, // ொ
    0x0BCB, // ோ
    0x0BCC, // ௌ
  };

  /// Tamil Unicode block range for the "letter" classes.
  static final RegExp _tamilLetter = RegExp(r'[\u0B80-\u0BFF]');

  static bool hasLoneVowelSign(String text) {
    final chars = TextCleanup.nfc(text).runes.toList();
    for (var i = 0; i < chars.length; i++) {
      if (!_loneVowelSigns.contains(chars[i])) continue;
      // A vowel sign is "lone" when it is not preceded by a Tamil base
      // letter in the previous code point (ignoring spaces).
      var prev = i - 1;
      while (prev >= 0 && chars[prev] == 0x20) {
        prev--;
      }
      final before = prev >= 0 ? chars[prev] : 0;
      final isTamilBase =
          before >= 0x0B80 && before <= 0x0BBF || before == 0x0BCD;
      if (!isTamilBase) return true;
    }
    return false;
  }

  /// True when [text] has at least [minimumTamil] Tamil letters.
  static int countTamilLetters(String text) =>
      _tamilLetter.allMatches(text).length;

  static bool hasFewTamilLetters(String text, {int minimum = 10}) =>
      countTamilLetters(text) < minimum;

  /// Combines the heuristics: a page should be OCR'd when it clearly contains
  /// Tamil (some Tamil letters) but the extraction looks broken — either lone
  /// vowel signs or only a handful of Tamil letters amid otherwise non-Tamil
  /// content.
  static bool needsOcr(String text) {
    if (text.isEmpty) return false;
    final tamil = countTamilLetters(text);
    if (tamil < 3) return looksLikeBrokenLatinEncoding(text);
    if (hasLoneVowelSign(text)) return true;
    if (hasFewTamilLetters(text, minimum: 10)) return true;
    return hasBrokenMixedEncoding(text);
  }

  /// Detects partially-broken extraction: many Tamil letters, but vowel
  /// signs / conjunct glyphs were mapped onto Latin characters (ASCII
  /// `A x O …`, Latin-1 `Ā Ä Ÿ ×`, Latin Extended `Û`, …) or emitted as
  /// isolated combining marks (U+25CC dotted circle) — typical of legacy
  /// Tamil PDF fonts with a partial ToUnicode map. The page *looks* fine
  /// rendered, but the extracted text reads aloud as gibberish, so OCR it
  /// instead. Signature case: Latin letters *inside* Tamil words
  /// ("தமிழ்Ä", "Aற", "காO…") — clean Tamil text never mixes scripts
  /// within a word, and English words stay pure-Latin separate words.
  static bool hasBrokenMixedEncoding(String text) {
    if (countTamilLetters(text) < 3) return false;
    bool isLatinLetter(int r) =>
        (r >= 0x41 && r <= 0x5A) || // A-Z
        (r >= 0x61 && r <= 0x7A) || // a-z
        (r >= 0xC0 && r <= 0xFF && r != 0xF7) || // À-ÿ incl. × (0xD7)
        (r >= 0x100 && r <= 0x24F); // Latin Extended-A/B (Û, ĸ, …)
    var suspicious = 0;
    for (final r in text.runes) {
      if (r >= 0xC0 && r <= 0xFF && r != 0xD7 && r != 0xF7) {
        suspicious++;
      } else if (r == 0x25CC) {
        suspicious++;
      }
    }
    if (suspicious >= 1) return true;
    var mixedWords = 0;
    for (final m in RegExp(r'\S+').allMatches(text)) {
      var hasTamil = false;
      var hasLatin = false;
      for (final r in m.group(0)!.runes) {
        if (r >= 0x0B80 && r <= 0x0BFF) hasTamil = true;
        if (isLatinLetter(r)) hasLatin = true;
      }
      if (hasTamil && hasLatin) mixedWords++;
    }
    return mixedWords >= 1;
  }

  /// Detects Tamil pages whose text layer was extracted through a legacy
  /// (non-Unicode) Tamil font: the glyphs map onto Latin letters and
  /// punctuation, so the result contains *zero* Tamil codepoints and
  /// [needsOcr] above misses it — the page then reads aloud as gibberish.
  ///
  /// Such text has very few vowels, many vowel-less "words", and stray
  /// punctuation (`;`, `|`, …) inside words. Normal English has a vowel
  /// ratio of ~0.35–0.45 and almost no vowel-less words of length ≥ 3.
  /// Only a heuristic: callers must OCR and accept the result only if it
  /// actually contains Tamil (see `OcrService.trustOcrOutput`).
  static bool looksLikeBrokenLatinEncoding(String text) {
    if (countTamilLetters(text) >= 3) return false; // handled by needsOcr
    final words = RegExp(r'\S+')
        .allMatches(text)
        .map((m) => m.group(0)!)
        .where((w) => w.length >= 3)
        .toList();
    if (words.length < 20) return false;

    var letters = 0;
    var vowels = 0;
    var noVowelWords = 0;
    var punctWords = 0;
    bool isVowel(int r) =>
        r == 0x61 || r == 0x65 || r == 0x69 || r == 0x6F || r == 0x75 || // aeiou
        r == 0x41 || r == 0x45 || r == 0x49 || r == 0x4F || r == 0x55; // AEIOU
    for (final w in words) {
      var wordHasVowel = false;
      var wordHasPunct = false;
      for (final r in w.runes) {
        final isLetter =
            (r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A);
        if (isLetter) {
          letters++;
          if (isVowel(r)) {
            vowels++;
            wordHasVowel = true;
          }
        } else if (r == 0x3B || r == 0x7C || r == 0x60 || r == 0x7E) {
          wordHasPunct = true; // ; | ` ~
        }
      }
      if (!wordHasVowel) noVowelWords++;
      if (wordHasPunct) punctWords++;
    }
    if (letters == 0) return false;
    final vowelRatio = vowels / letters;
    final noVowelFraction = noVowelWords / words.length;
    final punctFraction = punctWords / words.length;
    return punctFraction > 0.10 ||
        (vowelRatio < 0.20 && noVowelFraction > 0.45);
  }
}
