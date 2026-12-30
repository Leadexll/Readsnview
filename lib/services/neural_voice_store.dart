import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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

  /// Copies any APK-bundled voices (see [NeuralVoiceSpec.bundledAssetDir])
  /// from assets into the store dir, so those voices work fully offline
  /// with no first-use download. Runs on every startup but is a no-op once
  /// the files exist — or after the user deletes a bundled voice (marker
  /// file `<id>.deleted` next to the voice dirs, cleared by [download]).
  /// Never throws: a bundled-copy failure leaves the downloadable path.
  Future<void> ensureBundledVoices() async {
    for (final spec in neuralVoiceManifest) {
      final assetDir = spec.bundledAssetDir;
      if (assetDir == null) continue;
      if (await isDownloaded(spec.id)) continue;
      try {
        final marker = File('${await rootDir}/${spec.id}.deleted');
        if (marker.existsSync()) {
          await log.event('voice', 'bundled ${spec.id}: deleted by user, skipping');
          continue;
        }
        final dir = await voiceDir(spec);
        await Directory(dir).create(recursive: true);
        for (final name in [spec.modelFileName, spec.tokensFileName]) {
          final data = await rootBundle.load('$assetDir/$name');
          final bytes =
              data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
          final part = File('$dir/$name.part');
          await part.writeAsBytes(bytes, flush: true);
          if (part.lengthSync() != bytes.length || bytes.isEmpty) {
            await part.delete();
            throw StateError('bundled $name copy truncated');
          }
          await part.rename('$dir/$name');
        }
        await log.event('voice', 'bundled ${spec.id} installed from APK assets');
      } catch (e, st) {
        await log.error('ensureBundledVoices ${spec.id} failed: $e', st);
      }
    }
    await refreshStatus();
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
    try {
      await File('${await rootDir}/$voiceId.deleted').delete();
    } catch (_) {}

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
      if (tempFile.existsSync()) tempFile.deleteSync();
    } catch (_) {}

    try {
      final client = http.Client();
      IOSink? sink;
      try {
        final request = http.Request('GET', Uri.parse(spec.url));
        final response =
            await client.send(request).timeout(const Duration(seconds: 30));
        if (response.statusCode != 200) {
          throw StateError(
            'HTTP ${response.statusCode} downloading ${spec.url.split('/').last}',
          );
        }

        final contentLength = response.contentLength;
        final total = contentLength != null && contentLength > 0
            ? contentLength
            : spec.size;
        sink = tempFile.openWrite();
        var received = 0;
        var lastReported = 0.0;

        // Count bytes as they stream past. addStream() respects back-pressure,
        // so the network can never outrun the disk and pile up in memory.
        final counted = response.stream.map((chunk) {
          received += chunk.length;
          final p = (received / total).clamp(0.0, 0.99).toDouble();
          // Throttle UI updates: one rebuild per ~1% instead of per chunk.
          if (p - lastReported >= 0.01) {
            lastReported = p;
            _status[voiceId] = DownloadedVoiceStatus(
              status: NeuralVoiceStatus.downloading,
              progress: p,
            );
            notifyListeners();
          }
          return chunk;
        });
        // Abort if the connection stalls for 30 s.
        await sink.addStream(counted.timeout(const Duration(seconds: 30)));
        await sink.close();
        sink = null;
        await log.event(
            'download', 'streamed $received bytes (Content-Length: $total)');
      } finally {
        try {
          await sink?.close();
        } catch (_) {}
        client.close();
      }

      await _set(
        voiceId,
        const DownloadedVoiceStatus(
          status: NeuralVoiceStatus.downloading,
          progress: 0.99,
        ),
      );

      // Extract in a background isolate, streaming from disk to disk.
      // Nothing is ever held fully in memory (the old code kept several
      // copies of the archive in RAM, which could get the app killed).
      final extractDir = dir;
      final archivePath = tempFile.path;
      await runVoiceExtraction(archivePath, extractDir);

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
    if (spec.bundledAssetDir != null) {
      // Prevent ensureBundledVoices() from resurrecting it on next launch.
      try {
        await File('${await rootDir}/${spec.id}.deleted')
            .create(recursive: true);
      } catch (_) {}
    }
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


/// Streams a `.tar.bz2` voice package to disk and pulls out only the model
/// (`*.onnx`) and `tokens.txt`. Runs inside a background isolate.
///
/// 1. bzip2 -> temporary .tar file on disk (streamed, small memory use).
/// 2. Walk the tar headers and copy just the two files we need, in 1 MB
///    pieces. The large `espeak-ng-data` folder in the package is skipped.
Future<void> extractVoiceArchive(String archivePath, String outDir) async {
  final tarPath = '$archivePath.tar';
  final input = InputFileStream(archivePath);
  final output = OutputFileStream(tarPath);
  try {
    BZip2Decoder().decodeStream(input, output);
  } finally {
    input.closeSync();
    await output.close();
  }
  try {
    File(archivePath).deleteSync();
  } catch (_) {}

  final tar = File(tarPath).openSync();
  try {
    final length = tar.lengthSync();
    final header = Uint8List(512);
    String? longName;
    var pos = 0;
    while (pos + 512 <= length) {
      tar.setPositionSync(pos);
      if (tar.readIntoSync(header) < 512) break;
      if (header.every((b) => b == 0)) break; // end-of-archive marker

      var name = _tarString(header, 0, 100);
      final prefix = _tarString(header, 345, 155);
      if (prefix.isNotEmpty) name = '$prefix/$name';
      final size =
          int.tryParse(_tarString(header, 124, 12).trim(), radix: 8) ?? 0;
      final type = header[156];
      final dataStart = pos + 512;
      final padded = ((size + 511) ~/ 512) * 512;

      if (type == 0x4C) {
        // GNU long file name: the data block holds the real name.
        tar.setPositionSync(dataStart);
        final buf = tar.readSync(size);
        longName = _tarString(Uint8List.fromList(buf), 0, buf.length);
      } else if (type == 0x30 || type == 0) {
        final full = longName ?? name;
        longName = null;
        final base = full.split('/').last;
        String? target;
        if (base.endsWith('.onnx')) {
          target = 'model.onnx';
        } else if (base == 'tokens.txt') {
          target = 'tokens.txt';
        }
        if (target != null) {
          _copyTarRange(tar, dataStart, size, '$outDir/$target');
        }
      } else {
        longName = null;
      }
      pos = dataStart + padded;
    }
  } finally {
    tar.closeSync();
    try {
      File(tarPath).deleteSync();
    } catch (_) {}
  }
}

String _tarString(Uint8List bytes, int offset, int length) {
  var end = offset;
  final limit = offset + length;
  while (end < limit && end < bytes.length && bytes[end] != 0) {
    end++;
  }
  return String.fromCharCodes(bytes.sublist(offset, end));
}

void _copyTarRange(RandomAccessFile tar, int start, int size, String target) {
  final partPath = '$target.part';
  final out = File(partPath).openSync(mode: FileMode.write);
  try {
    tar.setPositionSync(start);
    var remaining = size;
    final buffer = Uint8List(1 << 20);
    while (remaining > 0) {
      final want = remaining < buffer.length ? remaining : buffer.length;
      final got = tar.readIntoSync(buffer, 0, want);
      if (got <= 0) break;
      out.writeFromSync(buffer, 0, got);
      remaining -= got;
    }
  } finally {
    out.closeSync();
  }
  final f = File(partPath);
  if (f.lengthSync() != size) {
    f.deleteSync();
    throw StateError('Voice archive is truncated or corrupt.');
  }
  f.renameSync(target);
}

/// Must stay top-level so the isolate closure cannot capture this.
Future<void> runVoiceExtraction(String archivePath, String outDir) {
  return Isolate.run(() => extractVoiceArchive(archivePath, outDir));
}
