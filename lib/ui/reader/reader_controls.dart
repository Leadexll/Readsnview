import 'package:flutter/material.dart';

import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../services/tts_service.dart';

class ReaderControls extends StatelessWidget {
  const ReaderControls({
    super.key,
    required this.tts,
    required this.hasWords,
    required this.onPlayPause,
    required this.onStop,
    required this.onNext,
    required this.onPrevious,
    required this.onSpeedChanged,
    required this.onVoicePick,
    this.preparing = false,
  });

  final TtsService tts;
  final bool hasWords;
  final bool preparing;
  final VoidCallback onPlayPause;
  final VoidCallback onStop;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final ValueChanged<double> onSpeedChanged;
  final VoidCallback onVoicePick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playing = tts.state == TtsState.playing;
    final l10n = context.l10n;
    final speedText = l10n.speedValue('${tts.speed.toStringAsFixed(1)}x');

    return SafeArea(
      top: false,
      child: Material(
        color: scheme.surface,
        elevation: 8,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              Spacing.md, Spacing.sm, Spacing.md, Spacing.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    iconSize: 32,
                    icon: const Icon(Icons.skip_previous),
                    tooltip: l10n.previousSentence,
                    onPressed: hasWords ? onPrevious : null,
                  ),
                  SizedBox(
                    width: 64,
                    height: 64,
                    child: FilledButton(
                      onPressed: hasWords ? onPlayPause : null,
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        shape: const CircleBorder(),
                      ),
                      child: preparing
                          ? const SizedBox(
                              width: 26,
                              height: 26,
                              child: CircularProgressIndicator(strokeWidth: 3),
                            )
                          : Icon(
                              playing ? Icons.pause : Icons.play_arrow,
                              size: 36,
                            ),
                    ),
                  ),
                  IconButton(
                    iconSize: 32,
                    icon: const Icon(Icons.skip_next),
                    tooltip: l10n.nextSentence,
                    onPressed: hasWords ? onNext : null,
                  ),
                  IconButton(
                    iconSize: 28,
                    icon: const Icon(Icons.stop),
                    tooltip: l10n.stop,
                    onPressed: hasWords ? onStop : null,
                  ),
                ],
              ),
              const SizedBox(height: Spacing.xs),
              Row(
                children: [
                  const Icon(Icons.speed, size: 20),
                  Expanded(
                    child: Slider(
                      value: tts.speed,
                      min: 0.5,
                      max: 2.0,
                      divisions: 6,
                      label: speedText,
                      onChanged: hasWords ? onSpeedChanged : null,
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    child: Text(speedText,
                        style: Theme.of(context).textTheme.labelMedium),
                  ),
                  IconButton(
                    icon: const Icon(Icons.record_voice_over),
                    tooltip: l10n.voiceTooltip,
                    onPressed: hasWords ? onVoicePick : null,
                  ),
                  IconButton(
                    icon: const Icon(Icons.tune),
                    tooltip: l10n.moreSettings,
                    onPressed:
                        hasWords ? () => _showSettingsSheet(context) : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSettingsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) {
        final l10n = context.l10n;
        final speedText = '${tts.speed.toStringAsFixed(1)}x';
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.playbackSettings,
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: Spacing.md),
                Text(l10n.speedLabel(speedText)),
                Slider(
                  value: tts.speed,
                  min: 0.5,
                  max: 2.0,
                  divisions: 15,
                  label: speedText,
                  onChanged: (v) {
                    onSpeedChanged(v);
                  },
                ),
                const SizedBox(height: Spacing.sm),
                FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.pop(context);
                    onVoicePick();
                  },
                  icon: const Icon(Icons.record_voice_over),
                  label: Text(l10n.chooseVoiceTitle),
                ),
                const SizedBox(height: Spacing.sm),
              ],
            ),
          ),
        );
      },
    );
  }
}
