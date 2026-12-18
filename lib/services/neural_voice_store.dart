import 'dart:async';
import 'dart:io';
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
    if (spec == null) return;
    if (_downloading != null) {
      throw StateError('Already downloading $_downloading. Wait for it to finish.');
    }
    _downloading = voiceId;

    await log.event('download', 'start $voiceId (${spec.size} bytes)');
    final dir = await voiceDir(spec);
    await Directory(dir).create(recursive: true);

    await _set(
      voiceId,
      const DownloadedVoiceStatus(
        status: NeuralVoiceStatus.downloading,
        progress: 0,
      ),
    );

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

        final bytes = <int>[];
        var received = 0;
        final total = response.contentLength ?? spec.size;
        await for (final chunk in response.stream) {
          bytes.addAll(chunk);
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
        await log.event('download', 'downloaded $received bytes, extracting...');

        final bz2 = BZip2Decoder().decodeBytes(Uint8List.fromList(bytes));
        final tar = TarDecoder().decodeBytes(bz2);

        String? foundOnnx;
        bool foundTokens = false;
        for (final entry in tar.files) {
          final fullName = entry.name;
          final name = fullName.split('/').last;
          await log.event('download', '  entry: $fullName (${entry.size} bytes)');

          if (name.endsWith('.onnx')) {
            foundOnnx = name;
            await File('$dir/model.onnx').writeAsBytes(entry.content);
            await log.event('download', '  -> wrote model.onnx from $name');
          } else if (name == 'tokens.txt') {
            foundTokens = true;
            await File('$dir/tokens.txt').writeAsBytes(entry.content);
            await log.event('download', '  -> wrote tokens.txt');
          }
        }

        if (foundOnnx == null) {
          throw StateError(
              'No .onnx file found in archive. Sherpa-onnx VITS packages '
              'contain a voice-named .onnx file — none was extracted.');
        }
        if (!foundTokens) {
          throw StateError(
              'tokens.txt not found in archive. This tar is not a valid '
              'sherpa-onnx pre-converted voice.');
        }

        final modelFile = File('$dir/model.onnx');
        final tokensFile = File('$dir/tokens.txt');
        if (modelFile.lengthSync() == 0) {
          throw StateError('model.onnx is empty after extraction');
        }
        if (tokensFile.lengthSync() == 0) {
          throw StateError('tokens.txt is empty after extraction');
        }

        await _set(
          voiceId,
          const DownloadedVoiceStatus(
            status: NeuralVoiceStatus.downloaded,
            progress: 1,
          ),
        );
        await log.event('download',
            'done $voiceId from=$foundOnnx model=${modelFile.lengthSync()}B tokens=${tokensFile.lengthSync()}B');
      } finally {
        client.close();
      }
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
