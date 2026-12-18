import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/debug_log.dart';
import 'neural_voice_manifest.dart';

enum NeuralVoiceStatus {
  notDownloaded,
  downloading,
  downloaded,
  error,
}

class DownloadedVoiceStatus {
  const DownloadedVoiceStatus({
    required this.status,
    required this.progress,
    this.error,
  });

  final NeuralVoiceStatus status;
  final double progress;
  final String? error;

  bool get isDownloaded => status == NeuralVoiceStatus.downloaded;
}

class NeuralVoiceStore extends ChangeNotifier {
  final Map<String, DownloadedVoiceStatus> _status = {};
  final Map<String, bool> _available = {};
  String? _downloading;

  static String? _rootDir;

  static Future<String> get rootDir async =>
      _rootDir ??= '${(await getApplicationSupportDirectory()).path}/tts_models';

  NeuralVoiceStore() {
    for (final spec in neuralVoiceManifest) {
      _status[spec.id] = const DownloadedVoiceStatus(
        status: NeuralVoiceStatus.notDownloaded,
        progress: 0,
      );
    }
  }

  /// Whether the catalog file for [voiceId] was confirmed reachable.
  /// Null means "not checked yet".
  bool? getVoiceAvailable(String voiceId) {
    final spec = neuralVoiceById(voiceId);
    if (spec == null) return false;
    return _available[voiceId];
  }

  /// Sends a HEAD request to confirm the catalog file exists. Never throws.
  Future<bool> checkVoiceAvailable(String voiceId) async {
    final spec = neuralVoiceById(voiceId);
    if (spec == null) return false;
    final cached = _available[voiceId];
    if (cached != null) return cached;
    try {
      final client = http.Client();
      try {
        final request = http.Request('HEAD', Uri.parse(spec.url));
        final response = await client.send(request);
        final ok = response.statusCode == 200;
        _available[voiceId] = ok;
        await log.event('voice', 'HEAD $voiceId -> ${response.statusCode} ok=$ok');
        return ok;
      } finally {
        client.close();
      }
    } catch (e, st) {
      await log.error('HEAD check failed for $voiceId: $e', st);
      _available[voiceId] = false;
      return false;
    }
  }

  /// Pre-check availability for voices that are not yet downloaded.
  Future<void> refreshAvailable() async {
    for (final spec in neuralVoiceManifest) {
      if (_status[spec.id]?.isDownloaded ?? false) continue;
      await checkVoiceAvailable(spec.id);
    }
    notifyListeners();
  }

  DownloadedVoiceStatus statusOf(String voiceId) =>
      _status[voiceId] ??
      const DownloadedVoiceStatus(
        status: NeuralVoiceStatus.notDownloaded,
        progress: 0,
      );

  List<NeuralVoiceSpec> voicesForLanguage(String language) =>
      neuralVoiceManifest.where((s) => s.language == language).toList();

  Future<String> voiceDir(NeuralVoiceSpec spec) async =>
      '${await rootDir}/${spec.dirName}';

  Future<bool> isDownloaded(String voiceId) async {
    final spec = neuralVoiceById(voiceId);
    if (spec == null) return false;
    final dir = await voiceDir(spec);
    return File('$dir/${spec.modelFileName}').existsSync() &&
        File('$dir/${spec.tokensFileName}').existsSync();
  }

  Future<void> refreshStatus() async {
    for (final spec in neuralVoiceManifest) {
      final downloaded = await isDownloaded(spec.id);
      _status[spec.id] = downloaded
          ? const DownloadedVoiceStatus(
              status: NeuralVoiceStatus.downloaded, progress: 1)
          : const DownloadedVoiceStatus(
              status: NeuralVoiceStatus.notDownloaded, progress: 0);
    }
    await log.event('voice', 'refresh done');
    notifyListeners();
  }

  Future<void> _set(String voiceId, DownloadedVoiceStatus s) async {
    _status[voiceId] = s;
    notifyListeners();
  }

  Future<void> download(String voiceId) async {
    final spec = neuralVoiceById(voiceId);
    if (spec == null) {
      await log.error('download: unknown voice $voiceId');
      return;
    }
    if (_downloading != null) {
      await log.warn('download: already downloading $_downloading');
      throw StateError(
          'Already downloading $_downloading. Wait for it to finish.');
    }
    _downloading = voiceId;

    await log.event('download', 'start $voiceId');
    final dir = await voiceDir(spec);
    await Directory(dir).create(recursive: true);

    await _set(
      voiceId,
      const DownloadedVoiceStatus(
        status: NeuralVoiceStatus.downloading,
        progress: 0,
      ),
    );

    final tempFile = File('$dir/download.tar.bz2');

    try {
      final client = http.Client();
      try {
        final request = http.Request('GET', Uri.parse(spec.url));
        final response = await client.send(request);
        if (response.statusCode != 200) {
          throw StateError(
            'HTTP ${response.statusCode} downloading ${spec.url.split('/').last}',
          );
        }

        final contentLength = response.contentLength;
        final total = contentLength != null && contentLength > 0
            ? contentLength
            : spec.size;
        final sink = tempFile.openWrite();
        var received = 0;
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            await _set(
              voiceId,
              DownloadedVoiceStatus(
                status: NeuralVoiceStatus.downloading,
                progress: (received / total).clamp(0.0, 0.99),
              ),
            );
          }
        }
        await sink.close();
        await log.event(
            'download', 'streamed $received bytes (Content-Length: $total)');
      } finally {
        client.close();
      }

      await _set(
        voiceId,
        const DownloadedVoiceStatus(
          status: NeuralVoiceStatus.downloading,
          progress: 0.99,
        ),
      );

      // Extract in a background isolate so the UI never freezes.
      final extractDir = dir;
      final extractPath = tempFile.path;

      await Isolate.run(() {
        final bz2Bytes = File(extractPath).readAsBytesSync();
        File(extractPath).deleteSync();
        final bz2 = BZip2Decoder().decodeBytes(Uint8List.fromList(bz2Bytes));
        final tar = TarDecoder().decodeBytes(bz2);

        for (final entry in tar.files) {
          final name = entry.name.split('/').last;
          if (name.endsWith('.onnx')) {
            File('$extractDir/model.onnx').writeAsBytesSync(entry.content);
          } else if (name == 'tokens.txt') {
            File('$extractDir/tokens.txt').writeAsBytesSync(entry.content);
          }
        }
      });

      final modelFile = File('$dir/model.onnx');
      final tokensFile = File('$dir/tokens.txt');
      if (!modelFile.existsSync() || modelFile.lengthSync() == 0) {
        throw StateError(
            'model.onnx missing or empty after extraction.');
      }
      if (!tokensFile.existsSync() || tokensFile.lengthSync() == 0) {
        throw StateError('tokens.txt missing or empty after extraction.');
      }

      await _set(
        voiceId,
        const DownloadedVoiceStatus(
          status: NeuralVoiceStatus.downloaded,
          progress: 1,
        ),
      );
      await log.event('download',
          'done $voiceId model=${modelFile.lengthSync()}B tokens=${tokensFile.lengthSync()}B');
    } catch (e, st) {
      await log.error('download $voiceId failed: $e', st);
      try {
        await tempFile.delete();
      } catch (_) {}
      await _set(
        voiceId,
        DownloadedVoiceStatus(
          status: NeuralVoiceStatus.error,
          progress: 0,
          error: '$e',
        ),
      );
      rethrow;
    } finally {
      _downloading = null;
    }
  }

  Future<void> delete(NeuralVoiceSpec spec) async {
    final dir = await voiceDir(spec);
    final d = Directory(dir);
    if (d.existsSync()) await d.delete(recursive: true);
    await _set(
      spec.id,
      const DownloadedVoiceStatus(
        status: NeuralVoiceStatus.notDownloaded,
        progress: 0,
      ),
    );
  }
}

String neuralVoiceSizeLabel(int bytes) {
  final mb = bytes / (1024 * 1024);
  return mb >= 1024
      ? '${(mb / 1024).toStringAsFixed(1)} GB'
      : '${mb.round()} MB';
}
