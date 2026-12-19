import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../services/settings_controller.dart';
import '../common/system_actions.dart';
import '../voices/voice_install_sheet.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key, this.isFirstRun = false});

  final bool isFirstRun;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: isFirstRun
          ? null
          : AppBar(title: Text(l10n.helpWelcomeTile)),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Spacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isFirstRun) ...[
                    const SizedBox(height: Spacing.lg),
                    Icon(
                      Icons.menu_book_rounded,
                      size: 64,
                      color: scheme.primary,
                    ),
                    const SizedBox(height: Spacing.md),
                  ],
                  Text(
                    l10n.welcomeTitle,
                    style: theme.textTheme.headlineMedium,
                  ),
                  const SizedBox(height: Spacing.sm),
                  Text(
                    l10n.welcomeIntro,
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: Spacing.lg),
                  _StepRow(number: '1', text: l10n.welcomeStepImport),
                  _StepRow(number: '2', text: l10n.welcomeStepPlay),
                  const SizedBox(height: Spacing.lg),
                  Card(
                    color: scheme.secondaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(Spacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.record_voice_over_outlined,
                                color: scheme.onSecondaryContainer,
                              ),
                              const SizedBox(width: Spacing.sm),
                              Expanded(
                                child: Text(
                                  l10n.welcomeVoicesTitle,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: scheme.onSecondaryContainer,
                                  ),
                                ),
                              ),
                              const SizedBox(width: Spacing.sm),
                              _CuteVoicePic(color: scheme.onSecondaryContainer),
                            ],
                          ),
                          const SizedBox(height: Spacing.sm),
                          Text(
                            l10n.welcomeVoicesBody,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSecondaryContainer,
                            ),
                          ),
                          const SizedBox(height: Spacing.md),
                          Wrap(
                            spacing: Spacing.sm,
                            runSpacing: Spacing.sm,
                            children: [
                              FilledButton.tonalIcon(
                                onPressed: () {
                                  showVoiceInstallSheet(context);
                                },
                                icon: const Icon(Icons.download_outlined),
                                label: Text(l10n.installVoiceData),
                              ),
                              OutlinedButton.icon(
                                onPressed: () {
                                  unawaited(
                                    launchSystemIntent(
                                      context,
                                      SystemIntent.ttsSettings,
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.settings_voice_outlined),
                                label: Text(l10n.openTtsSettings),
                              ),
                              OutlinedButton.icon(
                                onPressed: () {
                                  unawaited(
                                    launchSystemIntent(
                                      context,
                                      SystemIntent.systemSettings,
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.settings_outlined),
                                label: Text(l10n.openSystemSettings),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: Spacing.md),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.lightbulb_outline, size: 20, color: scheme.primary),
                      const SizedBox(width: Spacing.sm),
                      Expanded(
                        child: Text(
                          l10n.welcomeTipOffline,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Spacing.xl),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.lg, Spacing.xs, Spacing.lg, Spacing.md),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    if (isFirstRun) {
                      unawaited(
                        context.read<SettingsController>().completeOnboarding(),
                      );
                    } else {
                      Navigator.of(context).pop();
                    }
                  },
                  child: Text(
                    isFirstRun ? l10n.welcomeGetStarted : l10n.welcomeClose,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.number, required this.text});

  final String number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: theme.colorScheme.primary,
            foregroundColor: theme.colorScheme.onPrimary,
            child: Text(
              number,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onPrimary,
              ),
            ),
          ),
          const SizedBox(width: Spacing.sm),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(text, style: theme.textTheme.bodyLarge),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small decorative headphones-with-music-note illustration for the voices
/// card (top-right corner).
class _CuteVoicePic extends StatelessWidget {
  const _CuteVoicePic({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 56,
      height: 56,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: color.withOpacity(0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.headphones_rounded, size: 30, color: color),
          ),
          Positioned(
            top: -4,
            right: -2,
            child: Icon(Icons.music_note_rounded, size: 16, color: color),
          ),
          Positioned(
            bottom: -2,
            left: 2,
            child: Icon(Icons.favorite_rounded,
                size: 12, color: color.withOpacity(0.75)),
          ),
        ],
      ),
    );
  }
}
