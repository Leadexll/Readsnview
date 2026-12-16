import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math' as math;

/// Character encoding selected from the MOBI EXTH record (0x1005).
enum _Encoding { cp1252, utf8 }

/// Minimal, best-effort MOBI (PalmDB / PalmDOC) reader.
///
/// Supports the common unencrypted layouts:
///   * Compression type 1 (uncompressed) and type 2 (PalmDOC LZ77).
///   * CP-1252 and UTF-8 text (selected via the EXTH character-encoding
///     record, default CP-1252).
///   * EXTH metadata for title (0x1003) and encoding (0x1005).
///
/// DRM-protected books are not supported and throw [MobiException]. The
/// returned text is the book's raw text, which is usually HTML (KF7/KF8);
/// stripping of markup is done by the caller.
class MobiTextService {
  MobiTextService._();

  static Future<MobiBook> extract(String path) async {
    final bytes = await File(path).readAsBytes();
    return parse(bytes);
  }

  static MobiBook parse(Uint8List bytes) {
    if (bytes.length < 78 + 16) {
      throw const MobiException('File is too small to be a MOBI book');
    }

    final recordCount = _u16(bytes, 76);
    if (recordCount < 1) {
      throw const MobiException('MOBI file has no records');
    }

    final offsets = <int>[];
    for (var i = 0; i < recordCount; i++) {
      final entry = 78 + i * 8;
      if (entry + 8 > bytes.length) break;
      offsets.add(_u32(bytes, entry));
    }
    if (offsets.isEmpty) {
      throw const MobiException('Could not read MOBI record table');
    }

    final header = offsets[0];
    if (header + 20 > bytes.length) {
      throw const MobiException('Invalid MOBI header');
    }

    final compression = _u16(bytes, header);
    final textRecordCount = _u16(bytes, header + 8);
    final recordSize = _u16(bytes, header + 10);
    final encryption = _u16(bytes, header + 16);
    if (encryption != 0) {
      throw const MobiException(
          'This MOBI file is DRM-protected and cannot be read');
    }

    final exth = _parseExth(bytes, header + 20);
    final encoding = exth.encoding;
    final title = exth.title;

    final out = BytesBuilder(copy: false);
    for (var i = 1; i <= textRecordCount && i < offsets.length; i++) {
      final start = offsets[i];
      if (start >= bytes.length) continue;
      final end = (i + 1 < offsets.length)
          ? math.min(offsets[i + 1], bytes.length)
          : math.min(start + recordSize, bytes.length);
      final chunk = bytes.sublist(start, end);
      out.add(compression == 2 ? _palmDocDecompress(chunk) : chunk);
    }

    final raw = out.toBytes();
    final text = encoding == _Encoding.utf8
        ? utf8.decode(raw, allowMalformed: true)
        : _decodeCp1252(raw);

    return MobiBook(title: title, text: text);
  }

  static ({String? title, _Encoding encoding}) _parseExth(
      Uint8List bytes, int offset) {
    String? title;
    var encoding = _Encoding.cp1252;
    if (offset + 12 > bytes.length) {
      return (title: title, encoding: encoding);
    }
    if (ascii.decode(bytes.sublist(offset, offset + 4), allowInvalid: true) !=
        'EXTH') {
      return (title: title, encoding: encoding);
    }
    final headerLength = _u32(bytes, offset + 4);
    final recordCount = _u32(bytes, offset + 8);
    var cursor = offset + 12;
    final end = math.min(offset + headerLength, bytes.length);

    for (var i = 0; i < recordCount && cursor + 8 <= end; i++) {
      final type = _u32(bytes, cursor);
      final length = _u32(bytes, cursor + 4);
      if (length < 8 || cursor + length > bytes.length) break;
      final data = bytes.sublist(cursor + 8, cursor + length);
      if (type == 0x1003) {
        title = utf8.decode(data, allowMalformed: true).trim();
      } else if (type == 0x1005 && data.length >= 4) {
        final value = _u32(data, 0);
        if (value == 65001) {
          encoding = _Encoding.utf8;
        } else if (value == 1252) {
          encoding = _Encoding.cp1252;
        }
      }
      cursor += length;
    }
    return (title: title, encoding: encoding);
  }

  /// PalmDOC LZ77 decompression.
  static Uint8List _palmDocDecompress(Uint8List input) {
    final out = <int>[];
    var i = 0;
    while (i < input.length) {
      final c = input[i++];
      if (c == 0x00) {
        out.add(0x00);
      } else if (c <= 0x08) {
        // Copy the next c bytes literally.
        for (var j = 0; j < c && i < input.length; j++) {
          out.add(input[i++]);
        }
      } else if (c <= 0x7f) {
        out.add(c);
      } else if (c >= 0xc0) {
        // Space followed by (c ^ 0x80).
        out.add(0x20);
        out.add(c ^ 0x80);
      } else {
        // 0x80..0xbf: two-byte LZ77 back-reference.
        if (i >= input.length) break;
        final c2 = input[i++];
        final distance = (((c & 0x3f) << 8) | c2) >> 3;
        final length = (c2 & 0x07) + 3;
        final start = out.length - distance;
        if (start < 0) break;
        // Read from the live output so overlapping copies expand correctly.
        for (var j = 0; j < length; j++) {
          final index = start + j;
          if (index >= out.length) break;
          out.add(out[index]);
        }
      }
    }
    return Uint8List.fromList(out);
  }

  static String _decodeCp1252(Uint8List bytes) {
    // CP-1252 == ISO-8859-1 except for 0x80-0x9F which are real characters.
    const special = <int, int>{
      0x80: 0x20ac, // €
      0x82: 0x201a,
      0x83: 0x0192,
      0x84: 0x201e,
      0x85: 0x2026,
      0x86: 0x2020,
      0x87: 0x2021,
      0x88: 0x02c6,
      0x89: 0x2030,
      0x8a: 0x0160,
      0x8b: 0x2039,
      0x8c: 0x0152,
      0x8e: 0x017d,
      0x91: 0x2018,
      0x92: 0x2019,
      0x93: 0x201c,
      0x94: 0x201d,
      0x95: 0x2022,
      0x96: 0x2013,
      0x97: 0x2014,
      0x98: 0x02dc,
      0x99: 0x2122,
      0x9a: 0x0161,
      0x9b: 0x203a,
      0x9c: 0x0153,
      0x9e: 0x017e,
      0x9f: 0x0178,
    };
    final buffer = StringBuffer();
    for (final b in bytes) {
      buffer.writeCharCode(special[b] ?? b);
    }
    return buffer.toString();
  }

  static int _u16(Uint8List bytes, int offset) =>
      (bytes[offset] << 8) | bytes[offset + 1];

  static int _u32(Uint8List bytes, int offset) =>
      (bytes[offset] << 24) |
      (bytes[offset + 1] << 16) |
      (bytes[offset + 2] << 8) |
      bytes[offset + 3];
}

class MobiBook {
  const MobiBook({required this.title, required this.text});
  final String? title;
  final String text;
}

class MobiException implements Exception {
  const MobiException(this.message);
  final String message;
  @override
  String toString() => message;
}
