import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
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

  /// 0.0 - 1.0 while [NeuralVoiceStatus.downloading].
  final double progress;

  final String? error;

  bool get isDownloaded => status == NeuralVoiceStatus.downloaded;
}

/// Downloads and manages the offline neural voices on first use.
///
/// Models are streamed to disk (never loaded into memory as one blob) and
/// verified against pinned SHA-256, which also avoids the OOM crash that
/// occurred when the ~200 MB of models were copied from the bundle at play
/// time.
class NeuralVoiceStore extends ChangeNotifier {
  final Map<String, DownloadedVoiceStatus> _status = {};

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

  /// Recompute statuses from disk (called once at startup).
  Future<void> refreshStatus() async {
    for (final spec in neuralVoiceManifest) {
      final downloaded = await isDownloaded(spec.id);
      if (downloaded) {
        _status[spec.id] = const DownloadedVoiceStatus(
          status: NeuralVoiceStatus.downloaded,
          progress: 1,
        );
      } else {
        _status[spec.id] = const DownloadedVoiceStatus(
          status: NeuralVoiceStatus.notDownloaded,
          progress: 0,
        );
      }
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
    if (spec == null) return;
    await log.event('download', 'start $voiceId (${spec.onnx.size} bytes)');
    final dir = await voiceDir(spec);
    await Directory(dir).create(recursive: true);

    await _set(
      voiceId,
      const DownloadedVoiceStatus(
        status: NeuralVoiceStatus.downloading,
        progress: 0,
      ),
    );

    Future<void> onProgress(double fraction, String file) async {
      await _set(
        voiceId,
        DownloadedVoiceStatus(
          status: NeuralVoiceStatus.downloading,
          progress: fraction.clamp(0.0, 1.0),
        ),
      );
    }

    try {
      await log.event('download', 'fetching ${spec.modelFileName}');
      await _downloadFile(
        spec.onnx,
        '$dir/${spec.modelFileName}',
        onProgress,
      );
      await log.event('download', 'fetching ${spec.jsonFileName}');
      await _downloadFile(
        spec.json,
        '$dir/${spec.jsonFileName}',
        onProgress,
      );
      final jsonText =
          await File('$dir/${spec.jsonFileName}').readAsString();
      final tokens = generatePiperTokens(jsonText);
      await File('$dir/${spec.tokensFileName}').writeAsString(tokens);
      await _set(
        voiceId,
        const DownloadedVoiceStatus(
          status: NeuralVoiceStatus.downloaded,
          progress: 1,
        ),
      );
      await log.event('download', 'done $voiceId');
    } catch (e, st) {
      await log.error('download $voiceId failed: $e', st);
      await _set(
        voiceId,
        DownloadedVoiceStatus(
          status: NeuralVoiceStatus.error,
          progress: 0,
          error: '$e',
        ),
      );
      rethrow;
    }
  }

  Future<void> _downloadFile(
    NeuralVoiceFileSpec file,
    String path,
    Future<void> Function(double, String) onProgress,
  ) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(file.url));
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw StateError(
          'HTTP ${response.statusCode} downloading ${file.url.split('/').last}',
        );
      }

      final target = File('$path.part');
      await target.parent.create(recursive: true);
      final out = target.openWrite();

      final hexSink = _DigestSink();
      final converter = crypto.sha256.startChunkedConversion(hexSink);

      var received = 0;
      try {
        await for (final chunk in response.stream) {
          out.add(chunk);
          converter.add(chunk);
          received += chunk.length;
          await onProgress(
            file.size <= 0 ? 1.0 : received / file.size,
            file.url.split('/').last,
          );
        }
      } finally {
        converter.close();
        await out.close();
      }

      final digest = hexSink.last;
      if (digest == null) {
        throw StateError('No data downloaded for ${file.url.split('/').last}');
      }
      if (digest.toString() != file.sha256) {
        if (target.existsSync()) await target.delete();
        throw StateError(
          'Checksum mismatch for ${file.url.split('/').last}; '
          'download aborted for safety.',
        );
      }
      await target.rename(path);
    } finally {
      client.close();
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

class _DigestSink implements Sink<crypto.Digest> {
  crypto.Digest? last;

  @override
  void add(crypto.Digest data) {
    last = data;
  }

  @override
  void close() {}
}

/// Convenience for the voice sheet: megabytes label.
String neuralVoiceSizeLabel(int bytes) {
  final mb = bytes / (1024 * 1024);
  return mb >= 1024
      ? '${(mb / 1024).toStringAsFixed(1)} GB'
      : '${mb.round()} MB';
}