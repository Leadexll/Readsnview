import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/services/mobi_text_service.dart';

void setU32(Uint8List b, int offset, int value) {
  b[offset] = (value >> 24) & 0xff;
  b[offset + 1] = (value >> 16) & 0xff;
  b[offset + 2] = (value >> 8) & 0xff;
  b[offset + 3] = value & 0xff;
}

void setU16(Uint8List b, int offset, int value) {
  b[offset] = (value >> 8) & 0xff;
  b[offset + 1] = value & 0xff;
}

/// Builds a minimal, unencrypted, single-text-record MOBI file.
Uint8List buildBook(
  List<int> text, {
  int compression = 1,
  int encryption = 0,
}) {
  const headerLen = 20;
  const recordCount = 2;
  const tableSize = 78 + recordCount * 8;
  final headerOffset = tableSize;
  final textOffset = headerOffset + headerLen;
  final bytes = Uint8List(textOffset + text.length);

  setU16(bytes, 76, recordCount);
  setU32(bytes, 78, headerOffset);
  setU32(bytes, 78 + 8, textOffset);

  setU16(bytes, headerOffset, compression);
  setU32(bytes, headerOffset + 4, text.length);
  setU16(bytes, headerOffset + 8, 1);
  setU16(bytes, headerOffset + 10, text.length);
  setU16(bytes, headerOffset + 16, encryption);
  bytes.setRange(textOffset, bytes.length, text);
  return bytes;
}

void main() {
  test('reads uncompressed PalmDOC text', () {
    final bytes = buildBook('Hello MOBI'.codeUnits);
    final book = MobiTextService.parse(bytes);
    expect(book.text, 'Hello MOBI');
    expect(book.title, isNull);
  });

  test('decodes CP-1252 punctuation', () {
    // 0x92 = right single quotation mark in CP-1252.
    final bytes = buildBook(<int>[0x48, 0x65, 0x92, 0x6c, 0x6c, 0x6f]);
    final book = MobiTextService.parse(bytes);
    expect(book.text, 'He\u2019llo');
  });

  test('decompresses PalmDOC LZ77', () {
    // 0x03: copy next 3 bytes; 0x80 0x18: distance 3, length 3.
    final compressed = <int>[
      0x03,
      'a'.codeUnitAt(0),
      'b'.codeUnitAt(0),
      'c'.codeUnitAt(0),
      0x80,
      0x18,
    ];
    final bytes = buildBook(compressed, compression: 2);
    final book = MobiTextService.parse(bytes);
    expect(book.text, 'abcabc');
  });

  test('expands overlapping LZ77 copies', () {
    // Literal 'a', then distance 1 length 3 => 'aaaa'.
    final compressed = <int>[
      0x01,
      'a'.codeUnitAt(0),
      0x80,
      0x09, // distance (0x09 >> 3) = 1, length (0x09 & 7) + 3 = 4
    ];
    final bytes = buildBook(compressed, compression: 2);
    final book = MobiTextService.parse(bytes);
    // 1 literal + 4 copied = 5 'a' characters.
    expect(book.text, 'aaaaa');
  });

  test('rejects DRM-protected books', () {
    final bytes = buildBook('secret'.codeUnits, encryption: 1);
    expect(() => MobiTextService.parse(bytes), throwsA(isA<MobiException>()));
  });
}
