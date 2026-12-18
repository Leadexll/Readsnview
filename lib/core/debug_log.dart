import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class DebugLog {
  DebugLog._();

  static final DebugLog instance = DebugLog._();

  String? _path;
  final List<_LogEntry> _buffer = [];
  static const int _maxBuffer = 2000;

  Future<String> get filePath async {
    if (_path != null) return _path!;
    final dir = await getApplicationSupportDirectory();
    _path = '${dir.path}/readsnview_debug.log';
    return _path!;
  }

  Future<void> _write(String text) async {
    _buffer.add(_LogEntry(text));
    if (_buffer.length > _maxBuffer) _buffer.removeAt(0);
    try {
      final p = await filePath;
      final f = File(p);
      await f.writeAsString('$text\n', mode: FileMode.append);
    } catch (_) {}
  }

  String _ts() =>
      DateTime.now().toIso8601String();

  // ---- Public API ----

  Future<void> info(String message) async {
    final line = '${_ts()} I $message';
    debugPrint(line);
    await _write(line);
  }

  Future<void> warn(String message) async {
    final line = '${_ts()} W $message';
    debugPrint(line);
    await _write(line);
  }

  Future<void> error(String message, [StackTrace? stack]) async {
    final st = _truncateStack(stack);
    final line = '${_ts()} E $message${st.isNotEmpty ? '\n$st' : ''}';
    debugPrint(line);
    await _write(line);
  }

  static String _truncateStack(StackTrace? stack) {
    if (stack == null) return '';
    final lines = stack.toString().split('\n');
    if (lines.length <= 12) return stack.toString();
    return '${lines.take(12).join('\n')}\n  ... (${lines.length - 12} more frames)';
  }

  /// Convenience: event with a category tag.
  Future<void> event(String category, String message) async {
    final line = '${_ts()} > $category $message';
    debugPrint(line);
    await _write(line);
  }

  /// Read the entire log file into a string.
  Future<String> readAll() async {
    try {
      final p = await filePath;
      if (!File(p).existsSync()) return '';
      return await File(p).readAsString();
    } catch (e) {
      return 'Could not read log: $e';
    }
  }

  /// Read in-memory buffer (most recent entries).
  String buffer() => _buffer.map((e) => e.text).join('\n');

  /// Clear the log file.
  Future<void> clear() async {
    _buffer.clear();
    try {
      final p = await filePath;
      if (File(p).existsSync()) await File(p).delete();
    } catch (_) {}
    await info('Log cleared');
  }
}

class _LogEntry {
  _LogEntry(this.text);
  final String text;
}

/// Shorthand for the singleton.
DebugLog get log => DebugLog.instance;
