import '../models/book_format.dart';
import 'document_parser.dart';
import 'epub_parser.dart';
import 'txt_parser.dart';
import 'docx_parser.dart';
import 'html_parser.dart';
import 'mobi_parser.dart';

/// EPUB parser factory.
class EpubParserFactory implements DocumentParserFactory {
  const EpubParserFactory();

  @override
  DocumentParser create() => const EpubParser();
}

/// TXT parser factory.
class TxtParserFactory implements DocumentParserFactory {
  const TxtParserFactory();

  @override
  DocumentParser create() => const TxtParser();
}

/// DOCX parser factory.
class DocxParserFactory implements DocumentParserFactory {
  const DocxParserFactory();

  @override
  DocumentParser create() => const DocxParser();
}

/// HTML parser factory.
class HtmlParserFactory implements DocumentParserFactory {
  const HtmlParserFactory();

  @override
  DocumentParser create() => const HtmlParser();
}

/// MOBI parser factory.
class MobiParserFactory implements DocumentParserFactory {
  const MobiParserFactory();

  @override
  DocumentParser create() => const MobiParser();
}