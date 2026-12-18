import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/debug_log.dart';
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

void reportError(
  Object error,
  StackTrace? stack, {
  String source = 'zone',
}) {
  final message = '$error';
  final trace = stack?.toString() ?? '';
  final info = ErrorDisplayInfo(
    error: message,
    stackTrace: trace,
    source: source,
    timestamp: DateTime.now(),
  );
  currentError.value = info;
  log.error('[$source] $message', stack);
}

void initGlobalErrorHandlers() {
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    reportError(error, stack, source: 'platform');
    return true;
  };

  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    log.error(
      '[flutter] ${details.exception}',
      details.stack ?? StackTrace.current,
    );
  };
}

class ErrorOverlay extends StatelessWidget {
  const ErrorOverlay({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          child,
          ValueListenableBuilder<ErrorDisplayInfo?>(
            valueListenable: currentError,
            builder: (context, info, _) {
              if (info == null) return const SizedBox.shrink();
              return _ErrorBanner(info: info);
            },
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.info});
  final ErrorDisplayInfo info;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = '${info.timestamp} [${info.source}]\n'
        '${info.error}\n\n'
        '${info.stackTrace}';

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Material(
          elevation: 8,
          borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(Spacing.md)),
          color: scheme.errorContainer,
          child: Padding(
            padding:
                const EdgeInsets.fromLTRB(Spacing.md, Spacing.md, Spacing.sm, Spacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.error_outline,
                        color: scheme.onErrorContainer, size: 20),
                    const SizedBox(width: Spacing.sm),
                    Expanded(
                      child: Text(
                        '${info.source}: ${info.error}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style:
                            Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: scheme.onErrorContainer,
                                ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close,
                          size: 18, color: scheme.onErrorContainer),
                      onPressed: () => currentError.value = null,
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: text));
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                          const SnackBar(
                              content: Text('Error copied to clipboard')),
                        );
                      },
                      child: const Text('Copy'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
