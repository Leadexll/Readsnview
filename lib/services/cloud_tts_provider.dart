import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// Abstract interface for cloud TTS providers.
abstract class CloudTtsProvider {
  const CloudTtsProvider();

  /// Provider display name.
  String get displayName;

  /// Unique provider identifier.
  String get id;

  /// Supported language codes.
  List<String> get supportedLanguages;

  /// Synthesize [text] and return WAV bytes.
  Future<Uint8List> synthesize({
    required String text,
    required String languageCode,
    required String voiceName,
    double speed = 1.0,
    int pitch = 0,
  });

  /// Check if the provider is configured (has API key).
  Future<bool> isConfigured();

  /// Fetch available voices, optionally filtered to those whose language code
  /// starts with [languageCode] (e.g. "en" matches en-US, en-GB, ...).
  Future<List<CloudVoice>> listVoices({
    String? languageCode,
  });
}

/// Represents a cloud TTS voice.
class CloudVoice {
  const CloudVoice({
    required this.name,
    required this.languageCode,
    required this.ssmlGender,
    required this.naturalSampleRateHertz,
  });

  final String name;
  final String languageCode;
  final String ssmlGender;
  final int naturalSampleRateHertz;

  factory CloudVoice.fromJson(Map<String, dynamic> json) {
    // Google uses an array `languageCodes`; some voices may omit optional
    // fields. Be null-safe: never cast without a fallback.
    String language = '';
    final codes = json['languageCodes'];
    if (codes is List && codes.isNotEmpty) {
      language = '${codes.first}';
    }
    final singleCode = json['languageCode'];
    if (language.isEmpty &&
        singleCode is String &&
        singleCode.isNotEmpty) {
      language = singleCode;
    }
    return CloudVoice(
      name: json['name'] as String? ?? '',
      languageCode: language,
      ssmlGender: json['ssmlGender'] as String? ?? '',
      naturalSampleRateHertz:
          (json['naturalSampleRateHertz'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Google Cloud Text-to-Speech provider.
class GoogleCloudTtsProvider implements CloudTtsProvider {
  GoogleCloudTtsProvider({required this.apiKey});

  final String apiKey;

  @override
  String get displayName => 'Google Cloud TTS';

  @override
  String get id => 'google';

  @override
  List<String> get supportedLanguages => const [
    'en-US',
    'en-GB',
    'ta-IN',
  ];

  @override
  Future<bool> isConfigured() async => apiKey.isNotEmpty;

  @override
  Future<Uint8List> synthesize({
    required String text,
    required String languageCode,
    required String voiceName,
    double speed = 1.0,
    int pitch = 0,
  }) async {
    final url = Uri.parse(
      'https://texttospeech.googleapis.com/v1/text:synthesize?key=$apiKey',
    );

    final headers = <String, String>{
      'Content-Type': 'application/json',
      // Lets an Android-app-restricted key be evaluated (and fail clearly if
      // the SHA-1 isn't registered).
      'X-Android-Package': 'com.readsnview.app',
    };

    // NFC-normalize at the provider boundary so decomposed vowel signs
    // (especially Tamil) always synthesize cleanly regardless of caller.
    final normalizedText = unorm.nfc(text);
    final clampedRate = speed.clamp(0.25, 4.0).toDouble();
    final clampedPitch = pitch.toDouble().clamp(-20.0, 20.0).toDouble();
    final audioConfig = <String, dynamic>{
      'audioEncoding': 'LINEAR16',
      'speakingRate': clampedRate,
    };
    // Omit pitch when 0 so voices that reject the pitch parameter (e.g.
    // Chirp3-HD) succeed without error.
    if (clampedPitch != 0.0) {
      audioConfig['pitch'] = clampedPitch;
    }

    final body = {
      'input': {'text': normalizedText},
      'voice': {
        'languageCode': languageCode,
        'name': voiceName,
      },
      'audioConfig': audioConfig,
    };

    final response = await http
        .post(
          url,
          headers: headers,
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 30));

    if (response.statusCode != 200) {
      throw CloudTtsException(
        'Google TTS failed: ${response.statusCode} ${response.body}',
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final audioContent = data['audioContent'] as String?;
    if (audioContent == null) {
      throw const CloudTtsException('Google TTS returned no audio');
    }

    return base64Decode(audioContent);
  }

  @override
  Future<List<CloudVoice>> listVoices({
    String? languageCode,
  }) async {
    if (apiKey.isEmpty) {
      throw const CloudTtsException('API key not configured');
    }

    final url = Uri.parse(
      'https://texttospeech.googleapis.com/v1/voices?key=$apiKey',
    );

    final response = await http
        .get(
          url,
          headers: <String, String>{'X-Android-Package': 'com.readsnview.app'},
        )
        .timeout(const Duration(seconds: 30));

    if (response.statusCode != 200) {
      throw CloudTtsException(
        'Google TTS list voices failed: ${response.statusCode} ${response.body}',
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final voices = data['voices'] as List<dynamic>?;
    if (voices == null) return const [];

    final all = voices
        .map((v) => CloudVoice.fromJson(v as Map<String, dynamic>))
        .where((v) => v.name.isNotEmpty && v.languageCode.isNotEmpty)
        .toList();
    if (languageCode == null || languageCode.isEmpty) return all;
    final prefix = languageCode.toLowerCase();
    return all
        .where((v) => v.languageCode.toLowerCase().startsWith(prefix))
        .toList(growable: false);
  }
}

/// Exception for cloud TTS errors.
class CloudTtsException implements Exception {
  const CloudTtsException(this.message);
  final String message;

  @override
  String toString() => message;
}