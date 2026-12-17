import 'dart:typed_data';

import 'cloud_tts_provider.dart';

export 'cloud_tts_provider.dart' show CloudVoice;

/// Manages cloud TTS providers and synthesis.
class CloudTtsService {
  CloudTtsService({String? googleApiKey}) {
    if (googleApiKey != null && googleApiKey.isNotEmpty) {
      _providers['google'] = GoogleCloudTtsProvider(apiKey: googleApiKey);
    }
  }

  final Map<String, CloudTtsProvider> _providers = {};

  /// Get a provider by ID.
  CloudTtsProvider? getProvider(String id) => _providers[id];

  /// Get all configured providers.
  List<CloudTtsProvider> get configuredProviders =>
      _providers.values.toList();

  /// Check if any cloud provider is configured.
  bool get hasAnyProvider => _providers.isNotEmpty;

  /// Update or add a Google Cloud TTS provider.
  void setGoogleApiKey(String? apiKey) {
    if (apiKey == null || apiKey.isEmpty) {
      _providers.remove('google');
    } else {
      _providers['google'] = GoogleCloudTtsProvider(apiKey: apiKey);
    }
  }

  /// Synthesize text using the specified provider.
  Future<Uint8List> synthesize({
    required String providerId,
    required String text,
    required String languageCode,
    required String voiceName,
    double speed = 1.0,
    int pitch = 0,
  }) async {
    final provider = _providers[providerId];
    if (provider == null) {
      throw CloudTtsException('Provider "$providerId" not configured');
    }

    return provider.synthesize(
      text: text,
      languageCode: languageCode,
      voiceName: voiceName,
      speed: speed,
      pitch: pitch,
    );
  }

  /// Fetch available voices, optionally filtered by a language-code prefix
  /// (e.g. "en" matches en-US, en-GB, ...).
  Future<List<CloudVoice>> listVoices({
    String providerId = 'google',
    String? languageCode,
  }) async {
    final provider = _providers[providerId];
    if (provider == null) {
      throw CloudTtsException('Provider "$providerId" not configured');
    }

    return provider.listVoices(languageCode: languageCode);
  }
}