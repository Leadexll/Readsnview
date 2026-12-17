import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

class InitStep {
  const InitStep(this.name, {this.status = '', this.error = ''});
  final String name;
  final String status;
  final String error;

  InitStep copyWith({String? status, String? error}) =>
      InitStep(name, status: status ?? this.status, error: error ?? this.error);
}

class LoadingScreen extends StatelessWidget {
  const LoadingScreen({
    super.key,
    required this.steps,
    required this.onReady,
  });

  final List<InitStep> steps;
  final VoidCallback onReady;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasError = steps.any((s) => s.error.isNotEmpty);

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.menu_book, size: 64, color: Color(0xFF3D6B5C)),
                const SizedBox(height: Spacing.md),
                Text(
                  'ReadsnView',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: Spacing.sm),
                if (!hasError)
                  const Padding(
                    padding: EdgeInsets.only(bottom: Spacing.lg),
                    child: Text('Starting…'),
                  ),
                const SizedBox(height: Spacing.md),
                for (final step in steps)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        if (step.error.isNotEmpty)
                          const Icon(Icons.error, size: 16, color: Colors.red)
                        else if (step.status == 'done')
                          const Icon(Icons.check, size: 16, color: Colors.green)
                        else if (step.status == 'running')
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          const SizedBox(width: 16, height: 16),
                        const SizedBox(width: Spacing.sm),
                        Expanded(
                          child: Text(
                            step.name,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                        if (step.error.isNotEmpty)
                          Expanded(
                            flex: 2,
                            child: Text(
                              step.error,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: Colors.red),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                    ),
                  ),
                if (hasError) ...[
                  const SizedBox(height: Spacing.lg),
                  FilledButton(
                    onPressed: onReady,
                    child: const Text('Continue anyway'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
