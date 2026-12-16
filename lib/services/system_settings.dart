import 'package:flutter/services.dart';

/// Opens Android Text-to-Speech related settings screens.
class SystemSettings {
  const SystemSettings._();

  static const MethodChannel _channel = MethodChannel('readsnview/system');

  /// Opens the voice-data installer, falling back to TTS settings and then
  /// the main Android settings screen.
  static Future<String> openInstallVoiceData() =>
      _invoke('openInstallVoiceData');

  static Future<String> openTtsSettings() => _invoke('openTtsSettings');

  static Future<String> openSystemSettings() => _invoke('openSystemSettings');

  static Future<String> _invoke(String method) async {
    try {
      final result = await _channel.invokeMethod<String>(method);
      return result ?? 'unavailable';
    } on PlatformException {
      return 'unavailable';
    } on MissingPluginException {
      return 'unavailable';
    } catch (_) {
      return 'unavailable';
    }
  }
}
