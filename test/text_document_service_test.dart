import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/models/book_format.dart';
import 'package:readsnview/models/content_block.dart';
import 'package:readsnview/services/document_parser.dart';
import 'package:readsnview/services/document_tokenizer.dart';
import 'package:readsnview/services/docx_parser.dart';
import 'package:readsnview/services/epub_parser.dart';
import 'package:readsnview/services/exceptions.dart';
import 'package:readsnview/services/html_parser.dart';
import 'package:readsnview/services/mobi_parser.dart';
import 'package:readsnview/services/txt_parser.dart';

void main() {
  // Register parsers so getParserForFormat works in tests (main() does this
  // for the app; tests need it too).
  setUpAll(() {
    registerParserFactory(BookFormat.epub, const EpubParserFactory());
    registerParserFactory(BookFormat.txt, const TxtParserFactory());
    registerParserFactory(BookFormat.docx, const DocxParserFactory());
    registerParserFactory(BookFormat.html, const HtmlParserFactory());
    registerParserFactory(BookFormat.mobi, const MobiParserFactory());
  });

  group('bookFormatFromPath', () {
    test('maps known extensions', () {
      expect(bookFormatFromPath('a/b/book.pdf'), BookFormat.pdf);
      expect(bookFormatFromPath('BOOK.EPUB'), BookFormat.epub);
      expect(bookFormatFromPath('notes.txt'), BookFormat.txt);
      expect(bookFormatFromPath('page.HTML'), BookFormat.html);
      expect(bookFormatFromPath('doc.docx'), BookFormat.docx);
      expect(bookFormatFromPath('kindle.mobi'), BookFormat.mobi);
      expect(bookFormatFromPath('old.prc'), BookFormat.mobi);
    });

    test('returns null for unknown extensions', () {
      expect(bookFormatFromPath('image.png'), isNull);
      expect(bookFormatFromPath('noext'), isNull);
    });
  });

  group('DocumentTokenizer.tokenize', () {
    test('splits words and groups by sentence', () {
      final blocks = <ContentBlock>[
        const TextBlock(text: 'Hello world. How are you?', sentenceIndex: 0),
      ];
      final words = DocumentTokenizer.tokenize(blocks);
      expect(words.map((w) => w.text).toList(),
          ['Hello', 'world.', 'How', 'are', 'you?']);
      expect(List.generate(words.length, (i) => i),
          words.map((w) => w.index).toList());
      // 'Hello world.' is sentence 0; 'How are you?' is sentence 1.
      expect(words[0].sentenceIndex, 0);
      expect(words[1].sentenceIndex, 0);
      expect(words[2].sentenceIndex, 1);
      expect(words[4].sentenceIndex, 1);
      expect(words.every((w) => w.pageNumber == 1), isTrue);
    });

    test('tamil danda ends a sentence', () {
      final blocks = [
        const TextBlock(
            text: 'வணக்கம் உலகம். அடுத்து?', sentenceIndex: 0),
      ];
      final words = DocumentTokenizer.tokenize(blocks);
      expect(words.map((w) => w.text).toList(),
          ['வணக்கம்', 'உலகம்.', 'அடுத்து?']);
      expect(words[0].sentenceIndex, 0);
      expect(words[1].sentenceIndex, 0);
      expect(words[2].sentenceIndex, 1);
    });

    test('image blocks contribute no words', () {
      final block = ImageBlock(bytes: Uint8List(0), entryPath: 'x.png');
      expect(DocumentTokenizer.tokenize([block]), isEmpty);
    });

    test('empty input yields no words', () {
      expect(DocumentTokenizer.tokenize(const []), isEmpty);
      expect(
          DocumentTokenizer.tokenize(
              [const TextBlock(text: '', sentenceIndex: 0)]),
          isEmpty);
    });
  });

  group('DocumentParser', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('readsnview_text_test');
    });

    tearDown(() async {
      if (dir.existsSync()) await dir.delete(recursive: true);
    });

    test('extracts TXT paragraphs', () async {
      final file = File('${dir.path}/book.txt');
      await file.writeAsString(
          'Para one.\n\nPara two line.\nContinued here.\n');
      final parser = getParserForFormat(BookFormat.txt);
      final blocks = await parser.parse(file.path);
      expect(blocks.length, 2);
      expect(blocks[0], isA<TextBlock>());
      expect((blocks[0] as TextBlock).text, 'Para one.');
      expect((blocks[1] as TextBlock).text, 'Para two line. Continued here.');
    });

    test('throws on empty TXT', () async {
      final file = File('${dir.path}/empty.txt');
      await file.writeAsString('   \n\n  ');
      final parser = getParserForFormat(BookFormat.txt);
      expect(
        () => parser.parse(file.path),
        throwsA(isA<TextDocumentException>()),
      );
    });

    test('extracts HTML blocks and skips script/nav/style', () async {
      final file = File('${dir.path}/page.html');
      await file.writeAsString('''
        <html><head><title>T</title><style>b{color:red}</style></head>
        <body><nav>menu</nav><h1>Heading</h1>
        <p>First &lt;para&gt;.</p><p>Second para.</p>
        <script>evil()</script></body></html>
      ''');
      final parser = getParserForFormat(BookFormat.html);
      final blocks = await parser.parse(file.path);
      bool has(String s) =>
          blocks.any((b) => b is TextBlock && b.text.contains(s));
      expect(has('Heading'), isTrue);
      expect(has('First <para>'), isTrue);
      expect(has('Second para'), isTrue);
      expect(has('evil'), isFalse);
      expect(has('menu'), isFalse);
      expect(has('color:red'), isFalse);
    });

    test('extracts DOCX paragraphs', () async {
      final archive = Archive()
        ..add(ArchiveFile.string(
          'word/document.xml',
          '''<?xml version="1.0"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:r><w:t>First paragraph.</w:t></w:r></w:p>
    <w:p><w:r><w:t>Second </w:t></w:r><w:r><w:t>paragraph.</w:t></w:r></w:p>
    <w:tbl><w:tr><w:tc><w:p><w:r><w:t>In table.</w:t></w:r></w:p></w:tc></w:tr></w:tbl>
  </w:body>
</w:document>''',
        ));
      final file = File('${dir.path}/doc.docx');
      await file.writeAsBytes(ZipEncoder().encodeBytes(archive));

      final parser = getParserForFormat(BookFormat.docx);
      final blocks = await parser.parse(file.path);
      bool has(String s) =>
          blocks.any((b) => b is TextBlock && b.text.contains(s));
      expect(has('First paragraph'), isTrue);
      expect(has('Second paragraph'), isTrue);
      expect(has('In table'), isTrue);
    });

    test('throws on a non-zip DOCX', () async {
      final file = File('${dir.path}/bad.docx');
      await file.writeAsString('this is not a zip');
      final parser = getParserForFormat(BookFormat.docx);
      expect(
        () => parser.parse(file.path),
        throwsA(isA<TextDocumentException>()),
      );
    });

    test('extracts EPUB paragraphs', () async {
      final archive = Archive()
        ..add(ArchiveFile.string('mimetype', 'application/epub+zip'))
        ..add(ArchiveFile.string(
          'META-INF/container.xml',
          '''<?xml version="1.0"?>
<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>''',
        ))
        ..add(ArchiveFile.string(
          'OEBPS/content.opf',
          '''<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>My Book</dc:title></metadata>
  <manifest>
    <item id="c1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine><itemref idref="c1"/></spine>
</package>''',
        ))
        ..add(ArchiveFile.string(
          'OEBPS/chapter1.xhtml',
          '''<?xml version="1.0"?>
<html xmlns="http://www.w3.org/1999/xhtml">
  <head><title>Chapter 1</title></head>
  <body><p>Chapter one text.</p><p>More text here.</p></body>
</html>''',
        ));
      final file = File('${dir.path}/book.epub');
      await file.writeAsBytes(ZipEncoder().encodeBytes(archive));

      final parser = getParserForFormat(BookFormat.epub);
      final blocks = await parser.parse(file.path);
      final textBlocks = blocks.whereType<TextBlock>().toList();
      expect(
          textBlocks.any((b) => b.text.contains('Chapter one text')), isTrue);
      expect(textBlocks.any((b) => b.text.contains('More text here')), isTrue);
    });

    test('throws on a non-zip EPUB', () async {
      final file = File('${dir.path}/bad.epub');
      await file.writeAsString('nope');
      final parser = getParserForFormat(BookFormat.epub);
      expect(
        () => parser.parse(file.path),
        throwsA(isA<TextDocumentException>()),
      );
    });
  });
}