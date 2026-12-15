import 'dart:ui';

import 'package:pdfrx/pdfrx.dart';

import '../models/word_token.dart';

/// Extracts word tokens (text + bounding boxes) from a PDF using its text layer.
///
/// This preserves the original layout: the returned bounds map directly onto
/// the rendered PDF page, so highlights can be drawn on top of the page.
class PdfWordService {
  /// Extracts words for a single page. Returns an empty list when the page has
  /// no selectable text layer (e.g. a scanned document).
  static Future<PageWords> extractPage({
    required PdfDocument document,
    required int pageNumber, // 1-based
    required int startIndex,
    required int startSentenceIndex,
  }) async {
    final page = document.pages[pageNumber - 1];
    final pageText = await page.loadText();
    final fullText = pageText.fullText;
    if (fullText.trim().isEmpty) {
      return PageWords(
        pageNumber: pageNumber,
        words: const [],
        pageSize: Size(page.width, page.height),
      );
    }

    final words = <WordToken>[];
    var sentenceIndex = startSentenceIndex;
    var globalIndex = startIndex;

    final regex = RegExp(r'\S+');
    for (final match in regex.allMatches(fullText)) {
      final start = match.start;
      final end = match.end; // exclusive
      final text = match.group(0)!;
      final rect = _boundsForRange(pageText, start, end, page);
      if (rect == null) continue;
      words.add(WordToken(
        index: globalIndex++,
        text: text,
        sentenceIndex: sentenceIndex,
        pageNumber: pageNumber,
        bounds: rect,
      ));
      if (_endsSentence(text)) {
        sentenceIndex++;
      }
    }

    // Ensure we advance sentence index if the page ended mid-sentence but had content.
    if (words.isNotEmpty && !_endsSentence(words.last.text)) {
      sentenceIndex++;
    }

    return PageWords(
      pageNumber: pageNumber,
      words: words,
      pageSize: Size(page.width, page.height),
    );
  }

  static bool _endsSentence(String word) {
    return RegExp("[.!?][)\"']?\$").hasMatch(word);
  }

  /// Computes a bounding rectangle covering the character range [start, end)
  /// in PDF page coordinates.
  static Rect? _boundsForRange(
      PdfPageText pageText, int start, int end, PdfPage page) {
    Rect? union;
    try {
      final charRects = pageText.charRects;
      final limit = end.clamp(0, charRects.length);
      final begin = start.clamp(0, charRects.length);
      for (var i = begin; i < limit; i++) {
        final r = charRects[i];
        if (r == null) continue;
        final rect = _pdfRectToRect(r);
        union = union == null ? rect : union.expandToInclude(rect);
      }
      if (union != null) return union;
    } catch (_) {
      // Fall through to fragment-based fallback.
    }

    // Fallback: try fragment bounds for a coarse match.
    try {
      for (final fragment in pageText.fragments) {
        final fStart = fragment.index;
        final fEnd = fStart + fragment.length;
        final overlaps = start < fEnd && end > fStart;
        if (overlaps) {
          final rect = _pdfRectToRect(fragment.bounds);
          union = union == null ? rect : union.expandToInclude(rect);
        }
      }
    } catch (_) {}
    return union;
  }

  static Rect _pdfRectToRect(dynamic pdfRect) {
    // pdfrx PdfRect exposes left, top, right, bottom and toRect().
    try {
      final r = pdfRect.toRect();
      if (r is Rect) return r;
    } catch (_) {}
    try {
      return Rect.fromLTRB(
        (pdfRect.left as num).toDouble(),
        (pdfRect.top as num).toDouble(),
        (pdfRect.right as num).toDouble(),
        (pdfRect.bottom as num).toDouble(),
      );
    } catch (_) {}
    // Last resort.
    return Rect.zero;
  }
}

extension _RectUnion on Rect {
  Rect expandToInclude(Rect other) {
    final left = this.left < other.left ? this.left : other.left;
    final top = this.top < other.top ? this.top : other.top;
    final right = this.right > other.right ? this.right : other.right;
    final bottom = this.bottom > other.bottom ? this.bottom : other.bottom;
    return Rect.fromLTRB(left, top, right, bottom);
  }
}
