import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/models/word_token.dart';

void main() {
  test('WordToken holds index, text, sentence and bounds', () {
    const token = WordToken(
      index: 5,
      text: 'Hello',
      sentenceIndex: 2,
      pageNumber: 1,
      bounds: Rect.fromLTWH(10, 20, 30, 12),
    );
    expect(token.index, 5);
    expect(token.text, 'Hello');
    expect(token.sentenceIndex, 2);
    expect(token.pageNumber, 1);
    expect(token.bounds.left, 10);
  });
}
