import 'dart:io';

import 'package:html/parser.dart' as html_parser;
import 'package:html/dom.dart' as dom;

import '../models/content_block.dart';
import 'document_parser.dart';

/// HTML file parser factory.
class HtmlParserFactory implements DocumentParserFactory {
  const HtmlParserFactory();

  @override
  DocumentParser create() => const HtmlParser();
}

/// HTML file parser.
class HtmlParser implements DocumentParser {
  const HtmlParser();

  @override
  Future<List<ContentBlock>> parse(String path) async {
    final bytes = await File(path).readAsBytes();
    final text = _decodeTextBytes(bytes);
    return _htmlToDocument(text);
  }

  static List<ContentBlock> _htmlToDocument(String html) {
    final dom.Document doc;
    try {
      doc = html_parser.parse(html);
    } catch (_) {
      return <ContentBlock>[
        TextBlock(text: _cleanText(_stripHtmlTags(html)), sentenceIndex: 0),
      ];
    }

    final blocks = <ContentBlock>[];
    final body = doc.body;
    if (body != null) _walkBlocks(body, []);
    if (blocks.isEmpty) {
      final text = _cleanText(doc.documentElement?.text ?? '');
      if (text.isNotEmpty) blocks.add(TextBlock(text: text, sentenceIndex: 0));
    }

    String? title;
    final titleElements = doc.getElementsByTagName('title');
    if (titleElements.isNotEmpty) {
      final t = _cleanText(titleElements.first.text);
      if (t.isNotEmpty) {} // title = t; // not used currently
    }
    return blocks;
  }

  static const Set<String> _blockTags = <String>{
    'p', 'div', 'section', 'article', 'header', 'footer', 'aside', 'main',
    'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'blockquote', 'pre', 'ul', 'ol', 'li',
    'dl', 'dt', 'dd', 'table', 'thead', 'tbody', 'tfoot', 'tr', 'td', 'th',
    'caption', 'figure', 'figcaption', 'address', 'center', 'details',
    'summary', 'fieldset', 'form', 'hr', 'br',
  };

  static const Set<String> _skipTags = <String>{
    'script', 'style', 'noscript', 'template', 'svg', 'canvas', 'iframe',
    'nav',
  };

  static void _walkBlocks(dom.Element element, List<ContentBlock> out) {
    final tag = (element.localName ?? '').toLowerCase();
    if (_skipTags.contains(tag)) return;

    var hasBlockChild = false;
    for (final child in element.children) {
      if (_blockTags.contains((child.localName ?? '').toLowerCase())) {
        hasBlockChild = true;
        break;
      }
    }
    if (!hasBlockChild) {
      final text = _cleanText(element.text);
      if (text.isNotEmpty) out.add(TextBlock(text: text, sentenceIndex: 0));
      return;
    }

    final inline = <String>[];
    void flush() {
      final text = _cleanText(inline.join());
      if (text.isNotEmpty) out.add(TextBlock(text: text, sentenceIndex: 0));
      inline.clear();
    }

    for (final node in element.nodes) {
      if (node is dom.Text) {
        inline.add(node.text);
      } else if (node is dom.Element) {
        final t = (node.localName ?? '').toLowerCase();
        if (_skipTags.contains(t)) continue;
        if (_blockTags.contains(t)) {
          flush();
          _walkBlocks(node, out);
        } else {
          inline.add(node.text);
        }
      }
    }
    flush();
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