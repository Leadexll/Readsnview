import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Image provider that reads an image entry from a ZIP archive on demand.
class ZipArchiveImageProvider extends ImageProvider<ZipArchiveImageProvider> {
  const ZipArchiveImageProvider({
    required this.zipPath,
    required this.entryPath,
  });

  final String zipPath;
  final String entryPath;

  @override
  ImageStreamCompleter loadImage(
      ZipArchiveImageProvider key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAndDecode(key),
      scale: 1.0,
      informationCollector: () =>
          'Loading image from zip: ${key.entryPath}',
    );
  }

  Future<Codec> _loadAndDecode(ZipArchiveImageProvider key) async {
    final bytes = await _readZipEntry(key.zipPath, key.entryPath);
    return instantiateImageCodec(bytes);
  }

  static Future<Uint8List> _readZipEntry(String zipPath, String entryPath) async {
    final bytes = await File(zipPath).readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    final file = archive.files.firstWhere(
      (f) => f.name == entryPath,
      orElse: () => throw StateError('Entry not found: $entryPath'),
    );
    final bytes = file.readBytes();
    if (bytes == null) {
      throw StateError('Could not read entry: $entryPath');
    }
    return bytes;
  }
}