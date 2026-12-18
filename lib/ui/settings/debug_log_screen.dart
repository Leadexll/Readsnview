import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/debug_log.dart';
import '../../core/theme/app_theme.dart';

class DebugLogScreen extends StatefulWidget {
  const DebugLogScreen({super.key});

  @override
  State<DebugLogScreen> createState() => _DebugLogScreenState();
}

class _DebugLogScreenState extends State<DebugLogScreen> {
  String _text = '';
  bool _loading = true;

  static String _lastN(String full, int n) {
    final lines = full.split('\n');
    if (lines.length <= n) return full;
    return lines.sublist(lines.length - n).join('\n');
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final t = await log.readAll();
    if (!mounted) return;
    setState(() {
      _text = t.isEmpty ? 'No log entries yet.' : t;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Debug log'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Clear',
            onPressed: () async {
              await log.clear();
              await _load();
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _text.isEmpty
              ? const Center(child: Text('No log entries yet.'))
              : Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(Spacing.md),
                        child: SelectableText(
                          _text,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(fontFamily: 'monospace', height: 1.4),
                        ),
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                            Spacing.md, Spacing.xs, Spacing.md, Spacing.md),
                        child: Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () {
                                  Clipboard.setData(
                                      ClipboardData(text: _text));
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content: Text('Log copied to clipboard')),
                                  );
                                },
                                icon: const Icon(Icons.copy, size: 18),
                                label: const Text('Copy All'),
                              ),
                            ),
                            const SizedBox(width: Spacing.sm),
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: () {
                                  Clipboard.setData(ClipboardData(
                                      text: _lastN(_text, 50)));
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content: Text('Last 50 lines copied')),
                                  );
                                },
                                icon: const Icon(Icons.copy, size: 18),
                                label: const Text('Last 50'),
                              ),
                            ),
                            const SizedBox(width: Spacing.sm),
                            OutlinedButton.icon(
                              onPressed: _load,
                              icon: const Icon(Icons.refresh, size: 18),
                              label: const Text('Refresh'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
