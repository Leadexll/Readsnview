import 'dart:io';

import '../models/content_block.dart';
import 'document_parser.dart';

/// Plain text file parser factory.
class TxtParserFactory implements DocumentParserFactory {
  const TxtParserFactory();

  @override
  DocumentParser create() => const TxtParser();
}

/// Plain text file parser.
class TxtParser implements DocumentParser {
  const TxtParser();

  @override
  Future<List<ContentBlock>> parse(String path) async {
    final bytes = await File(path).readAsBytes();
    final text = _decodeTextBytes(bytes);
    final paragraphs = _splitParagraphs(text);
    if (paragraphs.isEmpty) {
      throw const TextDocumentException('No readable text found in this file.');
    }
    return paragraphs
        .map((p) => TextBlock(text: p, sentenceIndex: 0))
        .toList();
  }

  static List<String> _splitParagraphs(String text) {
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final paragraphs = <String>[];
    for (final block in text.split(RegExp(r'\n[ \t]*\n'))) {
      final cleaned = _cleanText(block);
      if (cleaned.isNotEmpty) paragraphs.add(cleaned);
    }
    return paragraphs;
  }

  static String _cleanText(String input) {
    return input
        .replaceAll(RegExp(r'[\u200B-\u200F\u202A-\u202E\u2060\uFEFF]', ' '))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _decodeTextBytes(Uint8List bytes) {
    var offset = 0;
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      offset = 3;
    }
    final slice = offset == 0 ? bytes : Uint8List.sublistView(bytes, offset);
    try {
      return utf8.decode(slice, allowMalformed: false);
    } catch (_) {
      return String.fromCharCodes(slice);
    }
  }
}

class TextDocumentException implements Exception {
  const TextDocumentException(this.message);
  final String message;
  @override
  String toString() => message;
}