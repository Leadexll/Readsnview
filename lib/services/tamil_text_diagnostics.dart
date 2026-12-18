import 'dart:math';

import 'text_cleanup.dart';

/// Backward-compatible wrapper around [TamilTextHeuristics].
///
/// New code should prefer [TamilTextHeuristics] (see text_cleanup.dart).
class TamilTextDiagnostics {
  static final _loneVowel = RegExp(r'[\u0BBE-\u0BCD]');
  static final _tamilLetter = RegExp(r'[\u0B80-\u0BFF]');

  static bool isLikelyBroken(String text) {
    if (text.isEmpty) return false;
    final tamilChars = _tamilLetter.allMatches(text).length;
    if (tamilChars < 5) return false;

    final loneVowels = _loneVowel.allMatches(text).length;
    final ratio = loneVowels / max(tamilChars, 1);
    return ratio > 0.15 || _hasOrphanVowel(text);
  }

  static bool _hasOrphanVowel(String text) {
    var prevIsTamil = false;
    for (final ch in text.runes) {
      final isTamil = ch >= 0x0B80 && ch <= 0x0BFF;
      final isVowel = ch >= 0x0BBE && ch <= 0x0BCD;
      if (isVowel && !prevIsTamil) return true;
      prevIsTamil = isTamil;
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
