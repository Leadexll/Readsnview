import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tesseract_ocr/ocr_engine_config.dart';
import 'package:tesseract_ocr/tesseract_ocr.dart';

import '../core/debug_log.dart';
import 'text_cleanup.dart';

/// One OCR-recognized word with its bounding box in image pixels
/// (origin top-left, x right, y down), as reported by Tesseract hOCR.
class OcrWordBox {
  const OcrWordBox({
    required this.text,
    required this.x0,
    required this.y0,
    required this.x1,
    required this.y1,
  });

  final String text;
  final int x0;
  final int y0;
  final int x1;
  final int y1;
}

/// Result of an OCR attempt for one page.
class OcrResult {
  const OcrResult({
    required this.text,
    required this.engine,
    this.confidence,
    this.wordBoxes = const [],
  });

  /// The recognized text (cleaned), or empty when nothing was found.
  /// When [wordBoxes] is non-empty this is the boxes' text joined with
  /// single spaces, so token i aligns with wordBoxes[i].
  final String text;

  /// Which engine produced the result: 'tesseract' or 'none'.
  final String engine;

  /// Optional recognition confidence (0..1) where the engine provides it.
  final double? confidence;

  /// Per-word boxes from Tesseract hOCR (empty on the plain-text path).
  /// Used to highlight the spoken word on the rendered page image.
  final List<OcrWordBox> wordBoxes;

  bool get isSuccessful => text.isNotEmpty;
}

/// Optical character recognition for PDF pages whose text layer is broken
/// (lone Tamil vowel signs / too few Tamil letters) or missing entirely
/// (scanned pages).
///
/// Engines, tried in order:
///  1. **Tesseract `tam`** — on-device, offline, free, no API key. Only the
///     Tamil model is bundled ([bundledOfflineLanguages]), so it is used for
///     pages that look Tamil or whose script is unknown (scanned). Results
///     from an unconfirmed page are validated before being trusted, so a
///     non-Tamil scan cannot come back as garbage.

/// When neither yields text the result is an empty [OcrResult] with
/// `engine == 'none'` and the page keeps whatever text layer it had.
class OcrService {
  OcrService();

  /// Languages bundled for offline OCR. Add more `.traineddata` files to
  /// `assets/tessdata/` and list them in `assets/tessdata_config.json`.
  static const List<String> bundledOfflineLanguages = <String>['tam'];

  /// The bundled offline language used for Tamil pages.
  static const String _tamil = 'tam';

  /// Minimum Tamil letters for a page to be treated as Tamil with confidence.
  static const int _tamilConfident = 3;

  /// Asset directory holding the bundled `.traineddata` files.
  static const String _tessDataAssetDir = 'assets/tessdata';

  /// Directory (under app support) the traineddata is staged into for Tesseract.
  static const String _tessDataStagedDirName = 'tessdata';

  String? _stagedTessDataPath;

  /// Circuit breaker, scoped to this service instance (one per document
  /// import): once Tesseract fails, don't retry it on every page.
  bool _tesseractFailed = false;

  /// Stages the bundled traineddata into app support and returns its directory.
  ///
  /// The path is passed to Tesseract explicitly rather than relying on the
  /// plugin's own asset-copy helper, so the datapath handed to the native
  /// engine is exactly the directory we wrote the files into. Written to a
  /// `.part` file and renamed so an interrupted copy cannot leave a truncated
  /// model that Tesseract would initialize on and return garbage for.
  Future<String?> _ensureTessData() async {
    if (_stagedTessDataPath != null) return _stagedTessDataPath;
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory('${support.path}/$_tessDataStagedDirName');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      for (final language in bundledOfflineLanguages) {
        final fileName = '$language.traineddata';
        final destination = File('${dir.path}/$fileName');
        final marker = File('${destination.path}.staged');
        if (await marker.exists() && await destination.exists()) {
          continue;
        }
        final data = await rootBundle.load('$_tessDataAssetDir/$fileName');
        final bytes = Uint8List.sublistView(data);
        final temp = File('${destination.path}.part');
        await temp.writeAsBytes(bytes, flush: true);
        await temp.rename(destination.path);
        await marker.writeAsString('${bytes.length}');
        await log.event('ocr', 'staged $fileName (${bytes.length}B)');
      }
      _stagedTessDataPath = dir.path;
      return _stagedTessDataPath;
    } catch (e) {
      await log.error('ocr tessdata staging failed: $e');
      return null;
    }
  }

  /// Recognize text from a rendered page image.
  ///
  /// [imageBytes] must be an encoded image (PNG/JPEG).
  /// [pageText] is the page's existing text layer (may be empty for scans); it
  /// drives offline-language selection. [languageHint] is an optional explicit
  /// language code ('ta' for Tamil).
  Future<OcrResult> recognize({
    required Uint8List imageBytes,
    String? languageHint,
    String pageText = '',
  }) async {
    final tamilConfident =
        TamilTextHeuristics.countTamilLetters(pageText) >= _tamilConfident;

    // 1) Offline Tesseract — no key, no network.
    final wantsTamil = tamilConfident ||
        (languageHint != null && languageHint.toLowerCase().startsWith('ta'));
    // A scanned page has no text layer, so the script is unknown; `tam` is the
    // only bundled model, so try it but validate the output below.
    final scannedUnknown = pageText.trim().isEmpty;
    if (!_tesseractFailed && (wantsTamil || scannedUnknown)) {
      final local = await _tesseract(imageBytes, _tamil);
      if (local != null && local.isSuccessful) {
        if (trustOcrOutput(pageText: pageText, ocrText: local.text)) {
          return local;
        }
        await log.event('ocr',
            'tesseract returned no Tamil for an unconfirmed page; falling through');
      }
    }

    await log.event(
        'ocr', 'no offline text recognized; OCR unavailable (offline only)');
    return const OcrResult(text: '', engine: 'none');
  }

  /// Whether text recognized by the Tamil model can be used for a page whose
  /// extracted text layer is [pageText].
  ///
  /// When the page's script was already confirmed Tamil we always trust the
  /// model. When it was not (a scan with no text layer) we only trust output
  /// that itself contains Tamil — running the Tamil model over an English page
  /// returns noise, and noise read aloud is worse than the broken text layer.
  @visibleForTesting
  static bool trustOcrOutput({
    required String pageText,
    required String ocrText,
  }) {
    if (ocrText.trim().isEmpty) return false;
    if (TamilTextHeuristics.countTamilLetters(pageText) >= _tamilConfident) {
      return true;
    }
    // Unconfirmed script (broken/empty text layer): accept when OCR
    // actually produced Tamil. >=1 is enough (a short title/heading) and
    // English-noise from the Tamil model contains no Tamil codepoints.
    return TamilTextHeuristics.countTamilLetters(ocrText) >= 1;
  }

  /// Parses Tesseract hOCR into word boxes, in reading order.
  ///
  /// Extracts every `<span class='ocrx_word' title='bbox x0 y0 x1 y1; …'>`
  /// element: the bbox (image pixels, top-left origin) plus the word text
  /// (HTML entities unescaped). Spans without a bbox are skipped.
  @visibleForTesting
  static List<OcrWordBox> parseHocrWords(String hocr) {
    final boxes = <OcrWordBox>[];
    final spanRe = RegExp(
      r"""<span[^>]*class=['"]ocrx_word['"][^>]*>([^<]*)</span>""",
    );
    final bboxRe = RegExp(r'bbox\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)');
    for (final m in spanRe.allMatches(hocr)) {
      final bbox = bboxRe.firstMatch(m.group(0)!);
      if (bbox == null) continue;
      final text = _unescapeHtml(m.group(1)!).trim();
      if (text.isEmpty) continue;
      boxes.add(OcrWordBox(
        text: text,
        x0: int.parse(bbox.group(1)!),
        y0: int.parse(bbox.group(2)!),
        x1: int.parse(bbox.group(3)!),
        y1: int.parse(bbox.group(4)!),
      ));
    }
    return boxes;
  }

  static String _unescapeHtml(String s) {
    return s
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
          final code = int.tryParse(m.group(1)!);
          return code == null ? m.group(0)! : String.fromCharCode(code);
        })
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&amp;', '&');
  }

  /// Runs on-device Tesseract with the bundled [language] model.
  ///
  /// The plugin takes an image *path*, so the encoded bytes are written to a
  /// temp file first and removed afterwards.
  Future<OcrResult?> _tesseract(Uint8List imageBytes, String language) async {
    final tessDataPath = await _ensureTessData();
    if (tessDataPath == null) {
      await log.error('ocr tesseract: no staged tessdata for $language');
      return null;
    }
    File? file;
    try {
      final dir = await getTemporaryDirectory();
      file = File(
        '${dir.path}/readsnview_ocr_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(imageBytes);

      // Prefer hOCR: it carries per-word bounding boxes, which the PDF
      // reader needs to highlight the spoken word on OCR'd pages. The
      // plugin's Dart API only exposes plain text, but its Android side
      // handles an 'extractHocr' method on the same channel (same args).
      try {
        final hocr = await const MethodChannel('tesseract_ocr')
            .invokeMethod<String>('extractHocr', <String, Object?>{
          'imagePath': file.path,
          'tessData': tessDataPath,
          'language': language,
          'engine': 'tesseract',
          'options': <String, dynamic>{
            TesseractConfig.pageSegMode: PageSegmentationMode.auto,
            TesseractConfig.preserveInterwordSpaces: '1',
          },
        });
        final boxes = hocr == null ? const <OcrWordBox>[] : parseHocrWords(hocr);
        if (boxes.isNotEmpty) {
          // Join without phrase-level cleanup so token i stays aligned
          // with wordBoxes[i]; NFC only.
          final joined = TextCleanup.nfc(boxes.map((b) => b.text).join(' '));
          await log.event('ocr',
              'tesseract[$language] hOCR recognized=${joined.length}c words=${boxes.length}');
          return OcrResult(text: joined, engine: 'tesseract', wordBoxes: boxes);
        }
      } catch (e) {
        await log.event('ocr', 'hOCR path failed, falling back to text: $e');
      }

      final raw = await TesseractOcr.extractText(
        file.path,
        config: OCRConfig(
          language: language,
          engine: OCREngine.tesseract,
          // Explicit datapath: the directory _ensureTessData wrote into.
          tessDataPath: tessDataPath,
          options: <String, dynamic>{
            TesseractConfig.pageSegMode: PageSegmentationMode.auto,
            TesseractConfig.preserveInterwordSpaces: '1',
          },
        ),
      );

      final cleaned = TextCleanup.clean(raw);
      await log.event('ocr',
          'tesseract[$language] recognized=${cleaned.length}c');
      return OcrResult(text: cleaned, engine: 'tesseract');
    } catch (e) {
      _tesseractFailed = true;
      await log.error('ocr tesseract[$language] failed: $e');
      return null;
    } finally {
      try {
        await file?.delete();
      } catch (_) {}
    }
  }

}
