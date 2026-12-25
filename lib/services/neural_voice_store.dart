import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/debug_log.dart';
import '../services/neural_tts_engine.dart';

enum NeuralVoiceStatus {
  notDownloaded,
  downloading,
  downloaded,
}

class DownloadedVoiceStatus {
  final NeuralVoiceStatus status;
  final double progress;
  DownloadedVoiceStatus({required this.status, required this.progress});
}

class NeuralVoiceStore extends ChangeNotifier {
  final Map<String, DownloadedVoiceStatus> _status = {};
  
  // Expose status for UI
  DownloadedVoiceStatus statusFor(String voiceId) => 
      _status[voiceId] ?? DownloadedVoiceStatus(status: NeuralVoiceStatus.notDownloaded, progress: 0.0);

  /// Refresh the status of all voices
  void refreshStatus() {
    for (final entry in _status.entries) {
      final voiceId = entry.key;
      final isDownloaded = entry.value.status.isDownloaded;
      _status[voiceId] = DownloadedVoiceStatus(
        status: isDownloaded ? NeuralVoiceStatus.downloaded : NeuralVoiceStatus.notDownloaded,
        progress: isDownloaded ? 1.0 : 0.0,
      );
    }
    notifyListeners();
  }

  Future<void> downloadVoice(
    String voiceId, {
    required NeuralVoiceSpec spec,
  }) async {
    final dir = await _getVoiceDir(voiceId);
    if (!dir.existsSync()) dir.createSync(recursive: true);

    _status[voiceId] = DownloadedVoiceStatus(
      status: NeuralVoiceStatus.downloading,
      progress: 0.0,
    );
    notifyListeners();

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

        final counted = response.stream.map((chunk) {
          received += chunk.length;
          final p = (received / total).clamp(0.0, 0.99).toDouble();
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

      _status[voiceId] = DownloadedVoiceStatus(
        status: NeuralVoiceStatus.downloading,
        progress: 0.99,
      );
      notifyListeners();

      final extractDir = dir.path;
      final archivePath = tempFile.path;
      await runVoiceExtraction(archivePath, extractDir);

      final modelFile = File('$dir/model.onnx');
      final tokensFile = File('$dir/tokens.txt');
      
      if (modelFile.existsSync() && tokensFile.existsSync()) {
        _status[voiceId] = DownloadedVoiceStatus(
          status: NeuralVoiceStatus.downloaded,
          progress: 1.0,
        );
      } else {
        throw StateError('Extraction failed: files missing');
      }
    } catch (e) {
      log.error('download failed: $e');
      _status[voiceId] = DownloadedVoiceStatus(
        status: NeuralVoiceStatus.notDownloaded,
        progress: 0.0,
      );
      rethrow;
    } finally {
      if (tempFile.existsSync()) tempFile.deleteSync();
      notifyListeners();
    }
  }

  Future<Directory> _getVoiceDir(String voiceId) async {
    final appDir = await getApplicationDocumentsDirectory();
    return Directory('${appDir.path}/neural_voices/$voiceId');
  }

  Future<String> formatSize(int bytes) async {
    final mb = bytes / 1024 / 1024;
    return mb >= 1024
        ? '${(mb / 1024).toStringAsFixed(1)} GB'
        : '${mb.round()} MB';
  }
}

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
      if (header.every((b) => b == 0)) break; 

      var name = _tarString(header, 0, 100);
      final prefix = _tarString(header, 345, 155);
      if (prefix.isNotEmpty) name = '$prefix/$name';
      final size =
          int.tryParse(_tarString(header, 124, 12).trim(), radix: 8) ?? 0;
      final type = header[156];
      final dataStart = pos + 512;
      final padded = ((size + 511) ~/ 512) * 512;

      if (type == 0x4C) {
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

class NeuralVoiceSpec {
  final String id;
  final String url;
  final int size;
  NeuralVoiceSpec({required this.id, required this.url, required this.size});
}

/// Runs [extractVoiceArchive] in a background isolate. Must stay top-level so
/// the closure cannot capture `this` (which cannot be sent to an isolate).
Future<void> runVoiceExtraction(String archivePath, String outDir) {
  return Isolate.run(() => extractVoiceArchive(archivePath, outDir));
}
