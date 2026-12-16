import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:html/dom.dart' as dom;
import 'package:xml/xml.dart';
import 'package:xml/extensions/find.dart';

import '../models/book_format.dart';
import '../models/content_block.dart';
import 'document_parser.dart';
import 'zip_archive_image_provider.dart';

/// EPUB parser factory.
class EpubParserFactory implements DocumentParserFactory {
  const EpubParserFactory();

  @override
  DocumentParser create() => const EpubParser();
}

/// EPUB parser that extracts text blocks and image blocks from an EPUB file.
class EpubParser implements DocumentParser {
  const EpubParser();

  @override
  Future<List<ContentBlock>> parse(String path) async {
    final bytes = await File(path).readAsBytes();
    return _epubFromBytes(bytes, path);
  }

  List<ContentBlock> _epubFromBytes(Uint8List bytes, String epubPath) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const TextDocumentException(
          'This does not look like a valid EPUB file.');
    }

    // Find container.xml
    final containerEntry = _findEntry(archive, 'META-INF/container.xml');
    if (containerEntry == null) {
      throw const TextDocumentException(
          'META-INF/container.xml is missing (not an EPUB?).');
    }
    final containerBytes = containerEntry.readBytes();
    if (containerBytes == null) {
      throw const TextDocumentException('Could not read the EPUB container.');
    }
    final XmlDocument container;
    try {
      container =
          XmlDocument.parse(utf8.decode(containerBytes, allowMalformed: true));
    } catch (_) {
      throw const TextDocumentException(
          'The EPUB container.xml is not valid XML.');
    }

    final rootfile = _firstOrNull(
        container.findAllElements('rootfile', namespaceUri: '*'));
    final opfPath = rootfile?.getAttribute('full-path');
    if (opfPath == null || opfPath.isEmpty) {
      throw const TextDocumentException(
          'The EPUB root file could not be located.');
    }

    final opfEntry = _resolveEntry(archive, '', opfPath);
    if (opfEntry == null) {
      throw TextDocumentException('The EPUB root file "$opfPath" is missing.');
    }
    final opfBytes = opfEntry.readBytes();
    if (opfBytes == null) {
      throw const TextDocumentException('Could not read the EPUB root file.');
    }
    final XmlDocument opf;
    try {
      opf = XmlDocument.parse(utf8.decode(opfBytes, allowMalformed: true));
    } catch (_) {
      throw const TextDocumentException(
          'The EPUB root file is not valid XML.');
    }

    final manifest = <String, _EpubItem>{};
    for (final item in opf.findAllElements('item', namespaceUri: '*')) {
      final id = item.getAttribute('id');
      final href = item.getAttribute('href');
      if (id == null || href == null) continue;
      manifest[id] = _EpubItem(
        href: href,
        mediaType: item.getAttribute('media-type') ?? '',
      );
    }

    String? title;
    final metadata =
        _firstOrNull(opf.findAllElements('metadata', namespaceUri: '*'));
    if (metadata != null) {
      final t = _firstOrNull(
          metadata.findElements('title', namespaceUri: '*'));
      if (t != null) title = _cleanText(t.innerText);
    }

    final opfDir = _directoryOf(opfPath);
    final blocks = <ContentBlock>[];
    for (final ref in opf.findAllElements('itemref', namespaceUri: '*')) {
      final idref = ref.getAttribute('idref');
      if (idref == null) continue;
      final item = manifest[idref];
      if (item == null) continue;
      final type = item.mediaType.toLowerCase();
      if (!type.contains('xhtml') && !type.contains('html')) continue;
      final entry = _resolveEntry(archive, opfDir, item.href);
      if (entry == null) continue;
      final entryBytes = entry.readBytes();
      if (entryBytes == null) continue;
      final chapter = _htmlToDocument(
        utf8.decode(entryBytes, allowMalformed: true),
        epubPath: epubPath,
        baseDir: opfDir,
        itemHref: item.href,
      );
      if (blocks.isNotEmpty && blocks.last is! ImageBlock) {
        // Add a paragraph break between chapters
        blocks.add(const TextBlock(text: '', sentenceIndex: -1, style: null));
      }
      blocks.addAll(chapter.blocks);
    }

    if (blocks.isEmpty) {
      throw const TextDocumentException(
          'No readable text found in this EPUB.');
    }
    return blocks;
  }

  List<ContentBlock> _htmlToDocument(
    String html, {
    required String epubPath,
    required String baseDir,
    required String itemHref,
  }) {
    final dom.Document doc;
    try {
      doc = html_parser.parse(html);
    } catch (_) {
      return <ContentBlock>[
        TextBlock(
          text: _cleanText(_stripHtmlTags(html)),
          sentenceIndex: 0,
          style: null,
        ),
      ];
    }

    final blocks = <ContentBlock>[];
    final body = doc.body;
    if (body != null) {
      _walkBlocks(body, blocks, baseDir: '', itemHref: '');
    }

    if (blocks.isEmpty) {
      final text = _cleanText(doc.documentElement?.text ?? '');
      if (text.isNotEmpty) blocks.add(TextBlock(text: text, sentenceIndex: 0));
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

  static void _walkBlocks(dom.Element element, List<ContentBlock> out,
      {required String baseDir, required String itemHref}) {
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
          // Handle images
          if (t == 'img') {
            final src = node.attributes['src'];
            if (src != null && src.isNotEmpty) {
              // Resolve the image path
              final imagePath = _resolveImagePath(src, baseDir);
              if (imagePath != null) {
                out.add(ImageBlock(bytes: Uint8List(0), entryPath: imagePath));
              }
            }
          } else {
            _walkBlocks(node, out, baseDir: '', itemHref: '');
          }
        } else {
          inline.add(node.text);
        }
      }
    }
    flush();
  }

  static String? _resolveImagePath(String src, String baseDir) {
    // Resolve relative paths
    var clean = src.split('#').first.split('?').first;
    try {
      clean = Uri.decodeComponent(clean);
    } catch (_) {}
    if (clean.startsWith('data:')) return null; // data URI, skip for now
    return _normalizePath(baseDir.isEmpty ? clean : '$baseDir/$clean');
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

  static ArchiveFile? _findEntry(Archive archive, String name) {
    for (final file in archive.files) {
      if (file.name == name) return file;
    }
    return null;
  }

  static ArchiveFile? _resolveEntry(
      Archive archive, String baseDir, String href) {
    var clean = href.split('#').first.split('?').first;
    try {
      clean = Uri.decodeComponent(clean);
    } catch (_) {
      // Keep the raw href if it is not valid percent-encoding.
    }
    final candidates = <String>[
      _normalizePath(baseDir.isEmpty ? clean : '$baseDir/$clean'),
      _normalizePath(clean),
    ];
    for (final candidate in candidates) {
      final file = _findEntry(archive, candidate);
      if (file != null) return file;
    }
    final base = clean.split('/').last;
    if (base.isEmpty) return null;
    for (final file in archive.files) {
      final fileName = file.name;
      if (fileName.toLowerCase() == clean.toLowerCase()) return file;
      if (fileName.split('/').last == base) return file;
    }
    return null;
  }

  static String _normalizePath(String path) {
    final stack = <String>[];
    for (final segment in path.split('/')) {
      if (segment.isEmpty || segment == '.') continue;
      if (segment == '..') {
        if (stack.isNotEmpty) stack.removeLast();
        continue;
      }
      stack.add(segment);
    }
    return stack.join('/');
  }

  static String _directoryOf(String path) {
    final index = path.lastIndexOf('/');
    return index < 0 ? '' : path.substring(0, index);
  }

  static T? _firstOrNull<T>(Iterable<T> items) {
    for (final item in items) {
      return item;
    }
    return null;
  }
}

class _EpubItem {
  const _EpubItem({required this.href, required this.mediaType});
  final String href;
  final String mediaType;
}

class TextDocumentException implements Exception {
  const TextDocumentException(this.message);
  final String message;
  @override
  String toString() => message;
}