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
    if (tamil < 3) return false; // Not clearly Tamil.
    if (hasLoneVowelSign(text)) return true;
    return hasFewTamilLetters(text, minimum: 10);
  }
}
