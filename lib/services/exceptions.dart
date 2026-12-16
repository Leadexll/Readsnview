/// Base exception for document parsing errors.
class TextDocumentException implements Exception {
  const TextDocumentException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Exception for MOBI parsing errors.
class MobiException implements Exception {
  const MobiException(this.message);
  final String message;
  @override
  String toString() => message;
}