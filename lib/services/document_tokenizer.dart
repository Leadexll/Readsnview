import 'dart:ui';

import '../models/word_token.dart';
import '../models/content_block.dart';
import 'text_cleanup.dart';

/// Single tokenizer for all text blocks (replaces TextWordService).
class DocumentTokenizer {
  const DocumentTokenizer._();

  static final RegExp _wordRegex = RegExp(r'\S+');
  static final RegExp _sentenceEndRegex =
      RegExp(r'''[.!?।॥]["')\]]*$''');

  static List<WordToken> tokenize(List<ContentBlock> blocks) {
    final words = <WordToken>[];
    var index = 0;
    var sentenceIndex = 0;
    for (final block in blocks) {
      if (block is! TextBlock) continue; // images have no words
      // NFC-normalize the block text once before tokenizing so Tamil vowel
      // signs are in composed form (matches what TTS will receive).
      final normalized = TextCleanup.nfc(block.text);
      for (final match in _wordRegex.allMatches(normalized)) {
        final text = match.group(0)!;
        words.add(WordToken(
          index: index++,
          text: text,
          sentenceIndex: sentenceIndex,
          pageNumber: 1,
          bounds: Rect.zero,
        ));
        if (_sentenceEndRegex.hasMatch(text)) sentenceIndex++;
      }
      sentenceIndex++;
    }
    return words;
  }
}
