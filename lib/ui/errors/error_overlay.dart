import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/theme/app_theme.dart';

class ErrorDisplayInfo {
  ErrorDisplayInfo({
    required this.error,
    required this.stackTrace,
    required this.source,
    required this.timestamp,
  });

  final String error;
  final String stackTrace;
  final String source;
  final DateTime timestamp;
}

final ValueNotifier<ErrorDisplayInfo?> currentError =
    ValueNotifier<ErrorDisplayInfo?>(null);

Future<void> _appendToFile(String text) async {
  try {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/crash.log');
    await file.writeAsString('$text\n', mode: FileMode.append);
  } catch (_) {}
}

void reportError(
  Object error,
  StackTrace? stack, {
  String source = 'zone',
}) {
  final message = '$error';
  final trace = stack?.toString() ?? '';
  debugPrint('[$source] $message\n$trace');
  final info = ErrorDisplayInfo(
    error: message,
    stackTrace: trace,
    source: source,
    timestamp: DateTime.now(),
  );
  currentError.value = info;
  _appendToFile(
    '${info.timestamp.toIso8601String()} [$source] $message\n$trace\n---',
  );
}

void initGlobalErrorHandlers() {
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    reportError(error, stack, source: 'platform');
    return true;
  };

  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    reportError(
      details.exception,
      details.stack ?? StackTrace.current,
      source: 'flutter',
    );
  };
}

class ErrorOverlay extends StatelessWidget {
  const ErrorOverlay({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        ValueListenableBuilder<ErrorDisplayInfo?>(
          valueListenable: currentError,
          builder: (context, info, _) {
            if (info == null) return const SizedBox.shrink();
            return _ErrorScreen(info: info);
          },
        ),
      ],
    );
  }
}

class _ErrorScreen extends StatelessWidget {
  const _ErrorScreen({required this.info});
  final ErrorDisplayInfo info;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = '${info.timestamp} [${info.source}]\n'
        '${info.error}\n\n'
        '${info.stackTrace}';
    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: Container(
          color: scheme.errorContainer.withValues(alpha: 0.97),
          padding: const EdgeInsets.fromLTRB(Spacing.md, Spacing.lg, Spacing.md, Spacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.error_outline, color: scheme.onErrorContainer, size: 28),
                  const SizedBox(width: Spacing.sm),
                  Expanded(
                    child: Text(
                      'App error — ${info.source}',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Spacing.md),
              Expanded(
                child: SingleChildScrollView(
                  child: SelectableText(
                    text,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onErrorContainer,
                          fontFamily: 'monospace',
                          height: 1.4,
                        ),
                  ),
                ),
              ),
              const SizedBox(height: Spacing.md),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: text));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Error copied to clipboard')),
                        );
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copy error'),
                    ),
                  ),
                  const SizedBox(width: Spacing.sm),
                  OutlinedButton(
                    onPressed: () => currentError.value = null,
                    child: const Text('Dismiss'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
