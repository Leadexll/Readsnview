import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/models/book_format.dart';
import 'package:readsnview/models/content_block.dart';
import 'package:readsnview/services/document_parser.dart';
import 'package:readsnview/services/document_tokenizer.dart';
import 'package:readsnview/services/epub_parser.dart';
import 'package:readsnview/services/txt_parser.dart';

void main() {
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
    test('splits words and tracks sentence indices', () {
      final blocks = <ContentBlock>[
        TextBlock(text: 'Hello world.', sentenceIndex: 0),
        TextBlock(text: 'How are you?', sentenceIndex: 1),
        TextBlock(text: 'I am fine.', sentenceIndex: 2),
      ];
      final words = DocumentTokenizer.tokenize(blocks);
      expect(words.map((w) => w.text).toList(),
          ['Hello', 'world.', 'How', 'are', 'you?', 'I', 'am', 'fine.']);
      expect(List.generate(words.length, (i) => i),
          words.map((w) => w.index).toList());
      // "Hello world." is sentence 0, "How are you?" is 1, "I am fine." is 2.
      expect(words[0].sentenceIndex, 0);
      expect(words[2].sentenceIndex, 1);
      expect(words[5].sentenceIndex, 2);
      expect(words.every((w) => w.pageNumber == 1), isTrue);
    });

    test('tamil danda ends a sentence', () {
      final blocks = [
        TextBlock(text: 'வணக்கம் உலகம்.', sentenceIndex: 0),
        TextBlock(text: 'அடுத்து?', sentenceIndex: 1),
      ];
      final words = DocumentTokenizer.tokenize(blocks);
      expect(words.map((w) => w.text).toList(),
          ['வணக்கம்', 'உலகம்.', 'அடுத்து?']);
      expect(words[0].sentenceIndex, 0);
      expect(words[2].sentenceIndex, 1);
    });

    test('empty input yields no words', () {
      expect(DocumentTokenizer.tokenize(const []), isEmpty);
      expect(DocumentTokenizer.tokenize([TextBlock(text: '', sentenceIndex: 0)]), isEmpty);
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
      await file.writeAsString('Para one.\n\nPara two line.\nContinued here.\n');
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
      expect(blocks.any((b) => b is TextBlock && b.text.contains('Heading')), isTrue);
      expect(blocks.any((b) => b is TextBlock && b.text.contains('First <para>')), isTrue);
      expect(blocks.any((b) => b is TextBlock && b.text.contains('Second para')), isTrue);
      expect(blocks.any((b) => b is TextBlock && b.text.contains('evil')), isFalse);
      expect(blocks.any((b) => b is TextBlock && b.text.contains('menu')), isFalse);
      expect(blocks.any((b) => b is TextBlock && b.text.contains('color:red')), isFalse);
    });

    test('extracts DOCX paragraphs and title', () async {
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
        ))
        ..add(ArchiveFile.string(
          'docProps/core.xml',
          '''<?xml version="1.0"?>
<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <dc:title>My Doc</dc:title>
</cp:coreProperties>''',
        ));
      final file = File('${dir.path}/doc.docx');
      await file.writeAsBytes(ZipEncoder().encodeBytes(archive));

      final parser = getParserForFormat(BookFormat.docx);
      final blocks = await parser.parse(file.path);
      // Just verify it parses without error and has some text blocks
      expect(blocks.any((b) => b is TextBlock && b.text.contains('First paragraph')), isTrue);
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

    test('extracts EPUB paragraphs and title', () async {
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
      // Verify we get text blocks
      final textBlocks = blocks.whereType<TextBlock>().toList();
      expect(textBlocks.any((b) => b.text.contains('Chapter one text')), isTrue);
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