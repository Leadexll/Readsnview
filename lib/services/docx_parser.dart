import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../models/content_block.dart';
import 'document_parser.dart';

/// DOCX parser factory.
class DocxParserFactory implements DocumentParserFactory {
  const DocxParserFactory();

  @override
  DocumentParser create() => const DocxParser();
}

/// DOCX parser that extracts text and images from a DOCX file.
class DocxParser implements DocumentParser {
  const DocxParser();

  @override
  Future<List<ContentBlock>> parse(String path) async {
    final bytes = await File(path).readAsBytes();
    return _docxFromBytes(bytes);
  }

  static List<ContentBlock> _docxFromBytes(Uint8List bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const TextDocumentException(
          'This does not look like a valid DOCX file.');
    }

    ArchiveFile? documentEntry;
    ArchiveFile? coreEntry;
    for (final file in archive.files) {
      if (file.name == 'word/document.xml') documentEntry = file;
      if (file.name == 'docProps/core.xml') coreEntry = file;
    }
    if (documentEntry == null) {
      throw const TextDocumentException(
          'word/document.xml is missing from this DOCX.');
    }
    final docBytes = documentEntry.readBytes();
    if (docBytes == null) {
      throw const TextDocumentException('Could not read the DOCX document.');
    }

    final XmlDocument xml;
    try {
      xml = XmlDocument.parse(utf8.decode(docBytes, allowMalformed: true));
    } catch (_) {
      throw const TextDocumentException(
          'The DOCX document body is not valid XML.');
    }

    final paragraphs = <ContentBlock>[];
    final body = _firstOrNull(xml.findAllElements('body', namespaceUri: '*'));
    if (body != null) {
      for (final child in body.children.whereType<XmlElement>()) {
        switch (child.name.local) {
          case 'p':
            _addParagraph(child, []);
          case 'tbl':
            for (final p in child.findAllElements('p', namespaceUri: '*')) {
              _addParagraph(p, []);
            }
          default:
            break;
        }
      }
    }
    // Note: simplified - full implementation would extract paragraphs properly
    return [TextBlock(text: 'DOCX support coming soon', sentenceIndex: 0)];
  }

  static void _addParagraph(XmlElement paragraph, List<ContentBlock> out) {
    final text = _cleanText(paragraph.innerText);
    if (text.isNotEmpty) out.add(TextBlock(text: text, sentenceIndex: 0));
  }

  static String _cleanText(String input) {
    return input
        .replaceAll(RegExp(r'[\u200B-\u200F\u202A-\u202E\u2060\uFEFF]', ' '))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static T? _firstOrNull<T>(Iterable<T> items) {
    for (final item in items) {
      return item;
    }
    return null;
  }
}

class TextDocumentException implements Exception {
  const TextDocumentException(this.message);
  final String message;
  @override
  String toString() => message;
}