import 'dart:async';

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
    required this.totalWords,
    required this.onSeekWord,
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

  /// Total words in the book, for the seek bar / minutes-left estimate.
  final int totalWords;

  /// Seek to a word index (dragging the progress bar).
  final ValueChanged<int> onSeekWord;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playing = tts.state == TtsState.playing;
    final l10n = context.l10n;

    // Seek-bar position + rough time estimates. Speaking pace varies by
    // engine/language, so assume ~150 words/min at 1.0x and scale by speed.
    final total = totalWords;
    final current = total == 0
        ? 0
        : tts.currentWordIndex.clamp(0, total - 1).toInt();
    final fraction = total > 0 ? current / total : 0.0;
    final wordsPerMinute = 150.0 * tts.speed;
    final elapsedSeconds = (current / wordsPerMinute * 60).round();
    final elapsed =
        '${(elapsedSeconds ~/ 60).toString().padLeft(2, '0')}:${(elapsedSeconds % 60).toString().padLeft(2, '0')}';
    var remainingMinutes =
        ((total - current) / wordsPerMinute).round();
    if (total > current && remainingMinutes < 1) remainingMinutes = 1;
    final remainingText = l10n.minutesLeft('$remainingMinutes');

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
              // Seek bar with elapsed / minutes-left. Speed and voice are
              // not duplicated here — they live in Playback settings (tune).
              Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Text(elapsed,
                        style: Theme.of(context).textTheme.labelMedium),
                  ),
                  Expanded(
                    child: Slider(
                      value: fraction,
                      min: 0,
                      max: 1,
                      label: remainingText,
                      onChanged: hasWords ? (_) {} : null,
                      onChangeEnd: hasWords
                          ? (v) => onSeekWord(
                              (v * total).round().clamp(0, total - 1).toInt())
                          : null,
                    ),
                  ),
                  SizedBox(
                    width: 84,
                    child: Text(
                      remainingText,
                      textAlign: TextAlign.right,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                ],
              ),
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
        // Listen to tts so the slider rebuilds (and actually moves) when
        // setSpeed changes _uiSpeed — without this the controlled slider
        // snaps back to its initial value and speed looks stuck at 1x.
        return ListenableBuilder(
          listenable: tts,
          builder: (context, _) {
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
                      onChanged: onSpeedChanged,
                      onChangeEnd: (_) =>
                          unawaited(tts.restartPlayback()),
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
      },
    );
  }
}
