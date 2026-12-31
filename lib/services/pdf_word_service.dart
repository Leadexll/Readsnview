import 'dart:ui';

import 'package:pdfrx/pdfrx.dart';

import '../core/debug_log.dart';
import '../models/word_token.dart';
import 'ocr_service.dart';
import 'tamil_text_diagnostics.dart';
import 'text_cleanup.dart';

/// Extracts word tokens (text + bounding boxes) from a PDF using its text layer.
///
/// This preserves the original layout: the returned bounds map directly onto
/// the rendered PDF page, so highlights can be drawn on top of the page.
///
/// When a page's text layer is clearly Tamil but looks broken (lone vowel
/// signs, very few Tamil letters), the page is passed through OCR
/// ([OcrService]) and the recognized words are used instead.
class PdfWordService {
  /// Extracts words for a single page. Returns an empty list when the page has
  /// no selectable text layer (e.g. a scanned document).
  static Future<PageWords> extractPage({
    required PdfDocument document,
    required int pageNumber, // 1-based
    required int startIndex,
    required int startSentenceIndex,
    OcrService? ocr,
    bool forceOcr = false,
  }) async {
    final page = document.pages[pageNumber - 1];
    // loadStructuredText returns the reading-order text plus per-character
    // geometry (origin bottom-left, PDF points).
    final pageText = await page.loadStructuredText(ensureLoaded: true);
    final fullText = pageText.fullText;
    final textLayerEmpty = fullText.trim().isEmpty;
    if (textLayerEmpty) {
      log.event('pdf', 'page $pageNumber: empty text layer');
    }

    final preview = TamilTextDiagnostics.preview(fullText);
    final broken = TamilTextDiagnostics.isLikelyBroken(fullText);
    if (broken) {
      log.warn('pdf page $pageNumber: BROKEN Tamil detected "$preview"');
    } else if (!textLayerEmpty) {
      log.event('pdf', 'page $pageNumber: "$preview"');
    }

    // If the page has no text layer, or its text layer looks broken / lacks
    // Tamil letters, attempt OCR to recover readable text. Legacy-font
    // Tamil pages extract as Latin gibberish (zero Tamil codepoints), so
    // they need the broken-Latin heuristic too — and a Tamil hint so the
    // OCR service actually runs its Tamil model on them. The OCR result
    // is still trusted only if it contains real Tamil letters.
    final brokenLatin =
        TamilTextHeuristics.looksLikeBrokenLatinEncoding(fullText);
    // Force-OCR (per-book latch or the Force OCR setting): OCR every
    // page of this book instead of trusting its text layer. The user
    // asked for "force OCR for this book" when the text layer is broken
    // legacy-font mojibake, so when forced we do not gate on heuristics.
    final tamilishPage =
        TamilTextHeuristics.countTamilLetters(fullText) >= 1 || brokenLatin;
    final needsOcr = forceOcr ||
        textLayerEmpty ||
        TamilTextDiagnostics.needsOcr(fullText) ||
        brokenLatin;
    ({String text, List<OcrWordBox> boxes, int imageWidth, int imageHeight})?
        ocrResult;
    if (needsOcr && ocr != null) {
      final reason = forceOcr
          ? 'forced'
          : (textLayerEmpty ? 'empty-text-layer' : 'heuristic');
      log.event('pdf', 'page $pageNumber: OCR ($reason)');
      ocrResult = await ocrPage(ocr, page,
          pageText: fullText,
          // Forced/heuristic Tamil OCR: always tell the OCR service to use
          // the bundled Tamil model.
          languageHint:
              (forceOcr || brokenLatin || tamilishPage) ? 'ta' : null);
    }
    final ocrText = ocrResult?.text;
    final ocrBoxes = ocrResult?.boxes ?? const <OcrWordBox>[];

    if (textLayerEmpty && (ocrText == null || ocrText.isEmpty)) {
      return PageWords(
        pageNumber: pageNumber,
        words: const [],
        pageSize: Size(page.width, page.height),
      );
    }

    final words = <WordToken>[];
    var sentenceIndex = startSentenceIndex;
    var globalIndex = startIndex;

    final usingOcr = ocrText != null && ocrText.isNotEmpty;
    final String source = usingOcr ? ocrText : fullText;
    final regex = RegExp(r'\S+');
    // OCR source text is the hOCR words joined in order, so token i maps
    // to wordBoxes[i]. Convert those image-pixel boxes to PDF coords for
    // highlighting; fall back to Rect.zero when boxes are unavailable.
    var ocrBoxIndex = 0;
    for (final match in regex.allMatches(source)) {
      final start = match.start;
      final end = match.end; // exclusive
      final text = TextCleanup.nfc(match.group(0)!);
      final Rect? rect;
      if (usingOcr) {
        rect = (ocrResult != null && ocrBoxIndex < ocrBoxes.length)
            ? _ocrBoxToPdfRect(
                ocrBoxes[ocrBoxIndex++], page, ocrResult.imageWidth, ocrResult.imageHeight)
            : Rect.zero;
      } else {
        rect = _boundsForRange(pageText, start, end);
      }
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

    await log.event('pdf',
        'page $pageNumber source=${usingOcr ? 'OCR' : 'text-layer'} words=${words.length}');
    return PageWords(
      pageNumber: pageNumber,
      words: words,
      pageSize: Size(page.width, page.height),
      usedOcr: usingOcr,
    );
  }

  /// Renders [page] and OCRs it (Tesseract `tam`, offline). Returns the
  /// recognized text plus per-word boxes and the render size, or null.
  /// Public so the reader's OCR preview can show one page's result
  /// before it is fed to TTS.
  ///
  /// [pageText] is the page's existing text layer; it tells [OcrService] which
  /// offline language to use (Tamil vs an unbundled script).
  static Future<
      ({String text, List<OcrWordBox> boxes, int imageWidth, int imageHeight})?>
      ocrPage(
    OcrService ocr,
    PdfPage page, {
    String pageText = '',
    String? languageHint,
  }) async {
    try {
      final image = await page.renderForDisplay(
        width: (page.width * 2).round(),
        height: (page.height * 2).round(),
      );
      if (image == null) {
        log.warn('pdf: OCR page ${page.pageNumber}: renderForDisplay returned null');
        return null;
      }
      try {
        final byteData =
            await image.toByteData(format: ImageByteFormat.png);
        if (byteData == null) return null;
        final result = await ocr.recognize(
          imageBytes: byteData.buffer.asUint8List(),
          pageText: pageText,
          languageHint: languageHint,
        );
        if (result.isSuccessful) {
          log.event('pdf',
              'page ${page.pageNumber}: OCR text=${result.text.length}c (${result.engine}) boxes=${result.wordBoxes.length}');
          return (
            text: result.text,
            boxes: result.wordBoxes,
            imageWidth: image.width,
            imageHeight: image.height,
          );
        }
      } finally {
        image.dispose();
      }
    } catch (e) {
      await log.error('pdf OCR failed: $e');
    }
    return null;
  }

  /// Converts a Tesseract hOCR word box (image pixels, top-left origin)
  /// into the stored PDF-coordinate rect convention (origin bottom-left,
  /// `top` field = pdfBottom — see [_pdfRectToRect]).
  static Rect _ocrBoxToPdfRect(
    OcrWordBox box,
    PdfPage page,
    int imageWidth,
    int imageHeight,
  ) {
    if (imageWidth <= 0 || imageHeight <= 0) return Rect.zero;
    final sx = page.width / imageWidth;
    final sy = page.height / imageHeight;
    return Rect.fromLTRB(
      box.x0 * sx,
      page.height - box.y1 * sy, // stored top = pdfBottom
      box.x1 * sx,
      page.height - box.y0 * sy, // stored bottom = pdfTop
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
