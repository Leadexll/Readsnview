import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/debug_log.dart';
import 'cloud_voice_settings.dart';
import 'text_cleanup.dart';

/// Result of an OCR attempt for one page.
class OcrResult {
  const OcrResult({required this.text, required this.engine, this.confidence});

  /// The recognized text (cleaned), or empty when nothing was found.
  final String text;

  /// Which engine produced the result: 'cloud-vision' or 'none'.
  final String engine;

  /// Optional recognition confidence (0..1) where the engine provides it.
  final double? confidence;

  bool get isSuccessful => text.isNotEmpty;
}

/// Optical character recognition for PDF pages whose text layer is broken
/// (lone Tamil vowel signs / too few Tamil letters).
///
/// Engines:
///  - Cloud Vision (via the user's Google Cloud API key, same key used for
///    cloud TTS) — used when a key is configured.
///  - Local Tesseract `tam` — not yet bundled; recognised as a future path.
///
/// When neither is available the result is an empty [OcrResult] with
/// `engine == 'none'` and the page is simply left on its (possibly broken)
/// text layer.
class OcrService {
  OcrService({CloudVoiceSettings? cloudSettings})
      : _cloudSettings = cloudSettings;

  final CloudVoiceSettings? _cloudSettings;

  CloudVoiceSettings? get cloudSettings => _cloudSettings;

  /// Recognize text from a rendered page image.
  ///
  /// [imageBytes] must be an encoded image (PNG/JPEG).
  /// [languageHint] prefers a language code ('ta' for Tamil).
  Future<OcrResult> recognize({
    required Uint8List imageBytes,
    String? languageHint,
  }) async {
    final key = await _googleKey();
    if (key == null) {
      await log.event('ocr', 'no cloud key configured; OCR unavailable');
      return const OcrResult(text: '', engine: 'none');
    }
    try {
      return await _cloudVision(imageBytes, key, languageHint);
    } catch (e) {
      await log.error('ocr cloud-vision failed: $e');
      return const OcrResult(text: '', engine: 'none');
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
    final first = responses.first as Map<String, dynamic>?;
    if (first == null) return const OcrResult(text: '', engine: 'cloud-vision');
    final error = first['error'] as Map<String, dynamic>?;
    if (error != null) {
      throw CloudVisionException(
        'Vision API error: ${error['message'] ?? error['code']}',
      );
    }
    final fullText = first['fullTextAnnotation'] as Map<String, dynamic>?;
    final raw = fullText?['text'] as String? ?? '';
    double? confidence;
    for (final annotation
        in (first['textAnnotations'] as List<dynamic>? ?? const [])) {
      if (annotation is Map<String, dynamic>) {
        final c = annotation['confidence'];
        if (c is num) {
          confidence = c.toDouble();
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
