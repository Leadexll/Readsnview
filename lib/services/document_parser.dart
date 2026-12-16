import 'dart:async';

import '../models/book_format.dart';
import '../models/content_block.dart';

/// Abstract interface for parsing a document file into a list of [ContentBlock]s.
abstract class DocumentParser {
  const DocumentParser();

  Future<List<ContentBlock>> parse(String path);
}

/// Factory for creating format-specific parsers.
abstract class DocumentParserFactory {
  const DocumentParserFactory();

  DocumentParser create();
}

/// Registry of format -> parser factory.
final Map<BookFormat, DocumentParserFactory> _parserFactories = {};

void registerParserFactory(BookFormat format, DocumentParserFactory factory) {
  _parserFactories[format] = factory;
}

DocumentParser getParserForFormat(BookFormat format) {
  final factory = _parserFactories[format];
  if (factory == null) {
    throw StateError('No parser registered for format: $format');
  }
  return factory.create();
}