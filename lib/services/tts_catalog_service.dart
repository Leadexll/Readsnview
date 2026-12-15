import 'dart:async';

import 'package:flutter/foundation.dart';

import 'tts_catalog.dart';
import 'tts_service.dart';

/// Loads and caches the device TTS catalog. Refreshing is explicit so we can
/// re-read installed voices after returning from Android settings.
class TtsCatalogService extends ChangeNotifier {
  TtsCatalogService({required this.ttsService});

  final TtsService ttsService;

  TtsCatalog _catalog = TtsCatalog.empty;
  TtsCatalog get catalog => _catalog;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  String? _error;
  String? get error => _error;

  bool _hasLoaded = false;
  Future<void>? _inFlight;

  Future<void> ensureCatalog() async {
    if (_hasLoaded) return;
    final pending = _inFlight;
    if (pending != null) {
      await pending;
      return;
    }
    await refresh();
  }

  Future<void> refresh() {
    final pending = _inFlight;
    if (pending != null) return pending;

    final completer = Completer<void>();
    final future = completer.future;
    _inFlight = future;
    unawaited(_runRefresh(completer, future));
    return future;
  }

  Future<void> _runRefresh(
    Completer<void> completer,
    Future<void> future,
  ) async {
    try {
      await _load();
    } catch (e) {
      _isLoading = false;
      _error = '$e';
    } finally {
      if (identical(_inFlight, future)) _inFlight = null;
      if (!completer.isCompleted) completer.complete();
    }
  }

  Future<void> _load() async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      final languages = await ttsService.getLanguages();
      final voices = await ttsService.getVoices();
      _catalog = TtsCatalog.fromEngine(languages, voices);
      _hasLoaded = true;
    } catch (e) {
      _error = '$e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
