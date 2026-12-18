import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/models/word_token.dart';
import 'package:readsnview/services/chunk_builder.dart';

List<WordToken> _words(String text) {
  final tokens = text.split(' ');
  return List.generate(tokens.length, (i) {
    return WordToken(
      index: i,
      text: tokens[i],
      sentenceIndex: i < 3 ? 0 : 1, // sentence 0 = first 3 words
      pageNumber: 1,
      bounds: Rect.zero,
    );
  });
}

void main() {
  group('ChunkBuilder', () {
    test('does not split words', () {
      final words = _words('one two three four five');
      final chunks = ChunkBuilder.build(words, startWordIndex: 0, maxChars: 10);
      // The loop adds a word while charCount < maxChars (checked before adding):
      // one->4, two->9, three->13 (>10 but word boundary kept intact).
      expect(chunks[0].map((w) => w.text).toList(),
          ['one', 'two', 'three']);
      expect(chunks[1].map((w) => w.text).toList(), ['four', 'five']);
    });

    test('groups whole sentences when under maxChars', () {
      final words = _words('one two three. four five.');
      // sentence 0 = words 0..2, sentence 1 = words 3,4
      final chunks = ChunkBuilder.build(words, startWordIndex: 0, maxChars: 100);
      expect(chunks.length, 2);
      expect(chunks[0].map((w) => w.text).toList(),
          ['one', 'two', 'three.']);
      expect(chunks[1].map((w) => w.text).toList(), ['four', 'five.']);
    });

    test('starts from startWordIndex', () {
      final words = _words('one two three. four five.');
      final chunks =
          ChunkBuilder.build(words, startWordIndex: 3, maxChars: 100);
      expect(chunks.length, 1);
      expect(chunks[0].map((w) => w.text).toList(), ['four', 'five.']);
    });

    test('single oversized word stays in one chunk', () {
      final words = _words('a verylongword');
      final chunks = ChunkBuilder.build(words, startWordIndex: 0, maxChars: 5);
      // A 12-char word cannot be split mid-word; it lands with the first word.
      expect(chunks.length, 1);
      expect(chunks[0].map((w) => w.text).toList(), ['a', 'verylongword']);
    });
  });
}
