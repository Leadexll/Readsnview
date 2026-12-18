import 'dart:ui';

import 'package:pdfrx/pdfrx.dart';

import '../core/debug_log.dart';
import '../models/word_token.dart';
import 'tamil_text_diagnostics.dart';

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
    // loadStructuredText returns the reading-order text plus per-character
    // geometry (origin bottom-left, PDF points).
    final pageText = await page.loadStructuredText(ensureLoaded: true);
    final fullText = pageText.fullText;
    if (fullText.trim().isEmpty) {
      log.event('pdf', 'page $pageNumber: empty text');
      return PageWords(
        pageNumber: pageNumber,
        words: const [],
        pageSize: Size(page.width, page.height),
      );
    }

    final preview = TamilTextDiagnostics.preview(fullText);
    final broken = TamilTextDiagnostics.isLikelyBroken(fullText);
    if (broken) {
      log.warn('pdf page $pageNumber: BROKEN Tamil detected "$preview"');
    } else {
      log.event('pdf', 'page $pageNumber: "$preview"');
    }

    final words = <WordToken>[];
    var sentenceIndex = startSentenceIndex;
    var globalIndex = startIndex;

    final regex = RegExp(r'\S+');
    for (final match in regex.allMatches(fullText)) {
      final start = match.start;
      final end = match.end; // exclusive
      final text = match.group(0)!;
      final rect = _boundsForRange(pageText, start, end);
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
    return RegExp(r'''[.!?][)"']?$''').hasMatch(word);
  }

  /// Computes a bounding rectangle covering the character range [start, end)
  /// in PDF page coordinates.
  static Rect? _boundsForRange(PdfPageText pageText, int start, int end) {
    Rect? union;
    for (final fragment in pageText.fragments) {
      final fStart = fragment.index;
      final fEnd = fStart + fragment.length;
      if (end <= fStart || start >= fEnd) {
        continue;
      }

      final localStart = (start - fStart).clamp(0, fragment.length);
      final localEnd = (end - fStart).clamp(0, fragment.length);
      if (localEnd <= localStart) {
        continue;
      }

      Rect? fragRect;
      final charRects = fragment.charRects;
      if (charRects.isNotEmpty) {
        final from = localStart.clamp(0, charRects.length);
        final to = localEnd.clamp(0, charRects.length);
        for (var i = from; i < to; i++) {
          final r = _pdfRectToRect(charRects[i]);
          fragRect = fragRect == null ? r : _union(fragRect, r);
        }
      }
      fragRect ??= _pdfRectToRect(fragment.bounds);
      union = union == null ? fragRect : _union(union, fragRect);
    }
    return union;
  }

  static Rect _pdfRectToRect(PdfRect pdfRect) {
    // Store raw PDF coordinates (origin bottom-left, units = PDF points)
    // as a normal Rect: top field = pdfBottom, bottom field = pdfTop.
    // This keeps Rect.inflate/contains semantics valid in PDF space.
    // The renderer converts to widget coordinates using the page height.
    return Rect.fromLTRB(
      pdfRect.left,
      pdfRect.bottom,
      pdfRect.right,
      pdfRect.top,
    );
  }

  static Rect _union(Rect a, Rect b) {
    final left = a.left < b.left ? a.left : b.left;
    final top = a.top < b.top ? a.top : b.top;
    final right = a.right > b.right ? a.right : b.right;
    final bottom = a.bottom > b.bottom ? a.bottom : b.bottom;
    return Rect.fromLTRB(left, top, right, bottom);
  }
}
