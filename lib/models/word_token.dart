import 'dart:ui';

/// A single word extracted from a document, with its position on the
/// original page. Speech and highlighting both index into this list.
class WordToken {
  const WordToken({
    required this.index,
    required this.text,
    required this.sentenceIndex,
    required this.pageNumber,
    required this.bounds,
  });

  /// Global index in the document word list.
  final int index;

  /// The word text as spoken/displayed.
  final String text;

  /// Sentence this word belongs to (for sentence highlight / navigation).
  final int sentenceIndex;

  /// 1-based page number in the source document.
  final int pageNumber;

  /// Bounding rectangle of the word on the page, in PDF page coordinates
  /// (points, origin at page bottom-left as pdfrx reports; the renderer
  /// converts to widget coordinates).
  final Rect bounds;
}

/// A page worth of extracted words.
class PageWords {
  const PageWords({
    required this.pageNumber,
    required this.words,
    required this.pageSize,
    this.usedOcr = false,
  });

  final int pageNumber;
  final List<WordToken> words;

  /// Page size in PDF points.
  final Size pageSize;

  /// True when this page's words came from OCR instead of the text layer.
  final bool usedOcr;
}
