import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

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
  List<String> get supportedLanguages => ['en-US', 'en-GB', 'ta-IN'];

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

    final body = {
      'input': {'text': text},
      'voice': {
        'languageCode': languageCode,
        'name': voiceName,
      },
      'audioConfig': {
        'audioEncoding': 'LINEAR16',
        'speakingRate': speed,
        'pitch': pitch,
      },
    };

    final response = await http.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );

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
}

/// Exception for cloud TTS errors.
class CloudTtsException implements Exception {
  const CloudTtsException(this.message);
  final String message;

  @override
  String toString() => message;
}