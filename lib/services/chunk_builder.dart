import '../models/word_token.dart';

/// Splits a word list into speech chunks.
///
/// Rules:
///  - Words are never split.
///  - Chunks break only at sentence ends (a word whose [WordToken.sentenceIndex]
///    differs from the previous) or at spaces (word boundaries) when a single
///    sentence exceeds [maxChars].
///  - The chunk starting position is [startWordIndex].
class ChunkBuilder {
  const ChunkBuilder._();

  /// Builds chunks of contiguous words from [words] starting at
  /// [startWordIndex], never exceeding [maxChars] characters per chunk.
  static List<List<WordToken>> build(
    List<WordToken> words, {
    int startWordIndex = 0,
    int maxChars = 400,
  }) {
    final chunks = <List<WordToken>>[];
    if (words.isEmpty) return chunks;
    var i = startWordIndex.clamp(0, words.length - 1);
    while (i < words.length) {
      final current = <WordToken>[];
      var charCount = 0;
      final sentence = words[i].sentenceIndex;
      while (i < words.length &&
          words[i].sentenceIndex == sentence &&
          charCount < maxChars) {
        current.add(words[i]);
        charCount += words[i].text.length + 1; // +1 for space
        i++;
      }
      if (current.isEmpty && i < words.length) {
        current.add(words[i]);
        i++;
      }
      chunks.add(current);
    }
    return chunks;
  }
}
