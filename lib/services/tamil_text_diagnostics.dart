import 'text_cleanup.dart';

/// Backward-compatible wrapper around [TamilTextHeuristics].
///
/// New code should prefer [TamilTextHeuristics] (see text_cleanup.dart).
class TamilTextDiagnostics {
  static final _tamilLetter = RegExp(r'[\u0B80-\u0BFF]');

  static bool isLikelyBroken(String text) {
    if (text.isEmpty) return false;
    final normalized = TextCleanup.nfc(text);
    final tamilChars = _tamilLetter.allMatches(normalized).length;
    if (tamilChars < 5) return false;

    return TamilTextHeuristics.hasLoneVowelSign(normalized) ||
        _hasOrphanVowel(normalized);
  }

  static bool _hasOrphanVowel(String text) {
    var prevIsTamilBase = false;
    for (final ch in text.runes) {
      final isTamilBase = (ch >= 0x0B80 && ch <= 0x0BB9);
      final isVowelSign = ch >= 0x0BBE && ch <= 0x0BCD;
      if (isVowelSign && !prevIsTamilBase) return true;
      prevIsTamilBase = isTamilBase;
    }
    return false;
  }

  static String preview(String text, [int maxChars = 100]) {
    if (text.length <= maxChars) return text;
    return text.substring(0, maxChars);
  }

  /// Delegates to [TamilTextHeuristics.needsOcr].
  static bool needsOcr(String text) => TamilTextHeuristics.needsOcr(text);
}
