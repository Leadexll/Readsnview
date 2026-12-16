import 'dart:io';

import '../models/content_block.dart';
import 'document_parser.dart';
import 'mobi_text_service.dart';

/// MOBI parser factory.
class MobiParserFactory implements DocumentParserFactory {
  const MobiParserFactory();

  @override
  DocumentParser create() => const MobiParser();
}

/// MOBI parser that wraps the existing MobiTextService.
class MobiParser implements DocumentParser {
  const MobiParser();

  @override
  Future<List<ContentBlock>> parse(String path) async {
    final MobiBook book;
    try {
      book = await MobiTextService.extract(path);
    } on MobiException catch (e) {
      throw TextDocumentException(e.message);
    }
    final raw = book.text;
    final htmlDoc = _htmlToDocument(raw);
    if (htmlDoc.isNotEmpty) {
      return htmlDoc;
    }
    // Some MOBI files store plain text rather than HTML.
    final plain = _stripHtmlTags(raw);
    final paragraphs = _splitParagraphs(plain);
    if (paragraphs.isEmpty) {
      throw const TextDocumentException(
          'No readable text found in this MOBI.');
    }
    return paragraphs.map((p) => TextBlock(text: p, sentenceIndex: 0)).toList();
  }

  static List<ContentBlock> _htmlToDocument(String html) {
    // Reuse HTML parser logic
    // For now return empty - would integrate with html_parser logic
    return <ContentBlock>[];
  }

  static List<String> _splitParagraphs(String text) {
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final paragraphs = <String>[];
    for (final block in normalized.split(RegExp(r'\n[ \t]*\n'))) {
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

  static String _stripHtmlTags(String input) {
    return input
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ');
  }
}

class TextDocumentException implements Exception {
  const TextDocumentException(this.message);
  final String message;
  @override
  String toString() => message;
}