/// Base exception for document parsing errors.
///
/// Single source of truth: all format parsers throw this, and tests match it
/// with `isA<TextDocumentException>()`. Keeping it here (rather than redefined
/// per parser) avoids ambiguous-import errors when a file imports several
/// parsers at once.
class TextDocumentException implements Exception {
  const TextDocumentException(this.message);
  final String message;
  @override
  String toString() => message;
}