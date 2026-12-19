import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:tesseract_ocr/ocr_engine_config.dart';
import 'package:tesseract_ocr/tesseract_ocr.dart';

import '../core/debug_log.dart';
import 'cloud_voice_settings.dart';
import 'text_cleanup.dart';

/// Result of an OCR attempt for one page.
class OcrResult {
  const OcrResult({required this.text, required this.engine, this.confidence});

  /// The recognized text (cleaned), or empty when nothing was found.
  final String text;

  /// Which engine produced the result: 'tesseract', 'cloud-vision' or 'none'.
  final String engine;

  /// Optional recognition confidence (0..1) where the engine provides it.
  final double? confidence;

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
///  2. **Google Cloud Vision** — when a Google Cloud key is configured. Covers
///     scripts we do not bundle offline (e.g. English scans).
///
/// When neither yields text the result is an empty [OcrResult] with
/// `engine == 'none'` and the page keeps whatever text layer it had.
class OcrService {
  OcrService({CloudVoiceSettings? cloudSettings})
      : _cloudSettings = cloudSettings;

  /// Languages bundled for offline OCR. Add more `.traineddata` files to
  /// `assets/tessdata/` and list them in `assets/tessdata_config.json`.
  static const List<String> bundledOfflineLanguages = <String>['tam'];

  /// The bundled offline language used for Tamil pages.
  static const String _tamil = 'tam';

  /// Minimum Tamil letters for a page to be treated as Tamil with confidence.
  static const int _tamilConfident = 3;

  final CloudVoiceSettings? _cloudSettings;

  CloudVoiceSettings? get cloudSettings => _cloudSettings;

  /// Asset directory holding the bundled `.traineddata` files.
  static const String _tessDataAssetDir = 'assets/tessdata';

  /// Directory (under app support) the traineddata is staged into for Tesseract.
  static const String _tessDataStagedDirName = 'tessdata';

  String? _stagedTessDataPath;

  /// Circuit breakers, scoped to this service instance (one per document
  /// import): once an engine fails, don't retry it on every page — a
  /// failing cloud call otherwise costs up to its 30s timeout per page.
  bool _tesseractFailed = false;
  bool _cloudVisionFailed = false;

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

    // 2) Cloud Vision fallback (covers scripts we do not bundle offline).
    final key = await _googleKey();
    if (key == null) {
      await log.event(
          'ocr', 'no offline text and no cloud key configured; OCR unavailable');
      return const OcrResult(text: '', engine: 'none');
    }
    if (_cloudVisionFailed) {
      return const OcrResult(text: '', engine: 'none');
    }
    try {
      return await _cloudVision(imageBytes, key, languageHint);
    } catch (e) {
      _cloudVisionFailed = true;
      await log.error('ocr cloud-vision failed: $e');
      return const OcrResult(text: '', engine: 'none');
    }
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
    return TamilTextHeuristics.countTamilLetters(ocrText) >= _tamilConfident;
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

  Future<String?> _googleKey() async {
    final settings = _cloudSettings;
    if (settings != null) return settings.googleApiKey;
    // Fall back to reading secure storage directly.
    final fresh = CloudVoiceSettings();
    await fresh.init();
    return fresh.googleApiKey;
  }

  Future<OcrResult> _cloudVision(
    Uint8List imageBytes,
    String apiKey,
    String? languageHint,
  ) async {
    final url = Uri.parse(
      'https://vision.googleapis.com/v1/images:annotate?key=$apiKey',
    );

    final base64 = base64Encode(imageBytes);
    final hints = <String>['ta'];
    if (languageHint != null && languageHint.isNotEmpty) {
      hints.add(languageHint);
    }

    final body = {
      'requests': [
        {
          'image': {'content': base64},
          'features': [
            {'type': 'TEXT_DETECTION'},
          ],
          'imageContext': {
            'languageHints': hints,
          },
        },
      ],
    };

    final response = await http
        .post(url,
            headers: <String, String>{
              'Content-Type': 'application/json',
              // Same package restriction as cloud TTS, so an Android-restricted
              // key works (or fails clearly if the SHA-1 isn't registered).
              'X-Android-Package': 'com.readsnview.app',
            },
            body: jsonEncode(body))
        .timeout(const Duration(seconds: 30));

    if (response.statusCode != 200) {
      throw CloudVisionException(
        'Vision API ${response.statusCode}: ${response.body}',
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final responses = data['responses'] as List<dynamic>?;
    if (responses == null || responses.isEmpty) {
      return const OcrResult(text: '', engine: 'cloud-vision');
    }
    final first = responses.first;
    if (first is! Map) {
      return const OcrResult(text: '', engine: 'cloud-vision');
    }
    final error = first['error'];
    if (error is Map) {
      throw CloudVisionException(
        'Vision API error: ${error['message'] ?? error['code']}',
      );
    }
    final fullText = first['fullTextAnnotation'];
    final raw = (fullText is Map ? fullText['text'] : null) as String? ?? '';
    double? confidence;
    final annotations = first['textAnnotations'];
    if (annotations is List) {
      for (final annotation in annotations) {
        if (annotation is Map && annotation['confidence'] is num) {
          confidence = (annotation['confidence'] as num).toDouble();
          break;
        }
      }
    }

    final cleaned = TextCleanup.clean(raw);
    await log.event('ocr',
        'cloud-vision recognized=${cleaned.length}c conf=${confidence?.toStringAsFixed(2) ?? 'n/a'}');
    return OcrResult(
      text: cleaned,
      engine: 'cloud-vision',
      confidence: confidence,
    );
  }
}

class CloudVisionException implements Exception {
  const CloudVisionException(this.message);
  final String message;

  @override
  String toString() => message;
}
