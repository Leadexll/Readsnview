import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores cloud TTS provider API keys securely.
class CloudVoiceSettings extends ChangeNotifier {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static const _googleApiKeyKey = 'cloud_tts_google_api_key';

  String? _googleApiKey;
  bool _isLoading = false;

  String? get googleApiKey => _googleApiKey;
  bool get isLoading => _isLoading;
  bool get isGoogleConfigured => _googleApiKey != null && _googleApiKey!.isNotEmpty;

  /// Load stored API keys from secure storage.
  Future<void> init() async {
    _isLoading = true;
    notifyListeners();

    try {
      _googleApiKey = await _storage.read(key: _googleApiKeyKey);
    } catch (e) {
      debugPrint('Failed to load cloud TTS keys: $e');
    }

    _isLoading = false;
    notifyListeners();
  }

  /// Save Google Cloud TTS API key.
  Future<void> setGoogleApiKey(String? key) async {
    _isLoading = true;
    notifyListeners();

    try {
      if (key == null || key.isEmpty) {
        await _storage.delete(key: _googleApiKeyKey);
        _googleApiKey = null;
      } else {
        await _storage.write(key: _googleApiKeyKey, value: key);
        _googleApiKey = key;
      }
    } catch (e) {
      debugPrint('Failed to save Google API key: $e');
      rethrow;
    }

    _isLoading = false;
    notifyListeners();
  }

  /// Clear all stored API keys.
  Future<void> clearAll() async {
    _isLoading = true;
    notifyListeners();

    try {
      await _storage.delete(key: _googleApiKeyKey);
      _googleApiKey = null;
    } catch (e) {
      debugPrint('Failed to clear cloud TTS keys: $e');
    }

    _isLoading = false;
    notifyListeners();
  }
}