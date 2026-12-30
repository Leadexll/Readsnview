import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/debug_log.dart';
import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../services/language_names.dart';
import '../../services/neural_voice_manifest.dart';
import '../../services/neural_voice_store.dart';
import '../../services/settings_controller.dart';
import '../../services/tts_service.dart';
import 'voice_picker_sheet.dart';

/// First page of voice picking: just the current voice and one
/// "All voices" button. The full list (offline + system) opens
/// on the next page via [_showAllVoicesSheet].
Future<void> showUnifiedVoiceSheet(
  BuildContext context, {
  required String languageCode,
}) async {
  final code = languageSubtag(languageCode);

  await showModalBottomSheet<void>(
    context: context,
    builder: (ctx) {
      final settings = ctx.read<SettingsController>();
      final tts = ctx.read<TtsService>();
      final voiceStore = ctx.watch<NeuralVoiceStore>();
      final l10n = ctx.l10n;

      final String summary;
      {
        final sid = settings.neuralVoiceSidFor(code);
        NeuralVoiceSpec? match;
        for (final spec in neuralVoiceManifest) {
          if (spec.language == code &&
              TtsService.neuralSidForVoiceId(spec.id) == sid &&
              voiceStore.statusOf(spec.id).isDownloaded) {
            match = spec;
            break;
          }
        }
        summary = match != null
            ? l10n.currentOfflineVoice(_labelForKey(ctx, match.labelKey))
            : l10n.currentSystemVoice;
      }

      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.chooseVoiceTitle,
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: Spacing.sm),
              Text(summary, style: Theme.of(ctx).textTheme.bodyMedium),
              const SizedBox(height: Spacing.lg),
              FilledButton.icon(
                onPressed: () {
                  final navigator = Navigator.of(ctx);
                  navigator.pop();
                  unawaited(_showAllVoicesSheet(
                    navigator.context,
                    languageCode: code,
                  ));
                },
                icon: const Icon(Icons.record_voice_over),
                label: Text(l10n.allVoicesTitle),
              ),
              const SizedBox(height: Spacing.sm),
              TextButton.icon(
                onPressed: () async {
                  Navigator.of(ctx).pop();
                  tts.disableNeural();
                          await showVoicePicker(
                      context, initialLanguageCode: code);
                },
                icon: const Icon(Icons.phone_android_outlined),
                label: Text(l10n.useSystemVoiceInstead),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> _showAllVoicesSheet(
  BuildContext context, {
  required String languageCode,
}) async {
  final code = languageSubtag(languageCode);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final settings = ctx.read<SettingsController>();
      final tts = ctx.read<TtsService>();
      final voiceStore = ctx.watch<NeuralVoiceStore>();
      final l10n = ctx.l10n;
      final maxHeight = MediaQuery.sizeOf(ctx).height * 0.92;

      // Pre-check HEAD so Download buttons show only for reachable files.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        voiceStore.refreshAvailable();
      });

      return SafeArea(
        top: false,
        child: SizedBox(
          height: maxHeight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.max,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.allVoicesTitle,
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: Spacing.md),
                // The whole list scrolls as one page. (Previously a
                // non-scrollable Column squeezed the top section to zero
                // height and pushed the Tamil voice off-screen.)
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                // ---- Offline neural voices (always visible) ----
                _SectionHeader(
                  title: l10n.cloudVoiceBundledSectionTitle,
                  subtitle: l10n.cloudVoiceBundledSectionSubtitle,
                ),
                const SizedBox(height: Spacing.sm),
                ..._buildOfflineVoices(
                  context,
                  settings,
                  tts,
                  voiceStore,
                  code,
                ),

                const Divider(),

                // ---- System voices ----
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.phone_android_outlined),
                  title: Text(l10n.useSystemVoiceInstead),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    tts.disableNeural();
                              await showVoicePicker(
                        context, initialLanguageCode: code);
                  },
                ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

List<Widget> _buildOfflineVoices(
  BuildContext context,
  SettingsController settings,
  TtsService tts,
  NeuralVoiceStore voiceStore,
  String code,
) {
  final l10n = context.l10n;
  return [
    for (final spec in neuralVoiceManifest)
      _OfflineVoiceTile(
        spec: spec,
        status: voiceStore.statusOf(spec.id),
        label: _labelForKey(context, spec.labelKey),
        available: voiceStore.getVoiceAvailable(spec.id),
        selected: code == spec.language &&
            settings.neuralVoiceSidFor(code) ==
                TtsService.neuralSidForVoiceId(spec.id),
        onSelect: () async {
          Navigator.of(context).pop();
          final sid = TtsService.neuralSidForVoiceId(spec.id);
          await settings.setNeuralVoiceSid(spec.language, sid);
          tts.configureNeural(languageCode: spec.language, sid: sid);
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.voiceUpdated)),
          );
        },
        onDownload: () async {
          try {
            await voiceStore.download(spec.id);
          } catch (e, st) {
            await log.error('voice download failed: $e', st);
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Download failed: $e')),
              );
            }
            return;
          }
          await tts.resetNeural();
          if (!context.mounted) return;
          final sid = TtsService.neuralSidForVoiceId(spec.id);
          await settings.setNeuralVoiceSid(spec.language, sid);
          tts.configureNeural(languageCode: spec.language, sid: sid);
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  '${_labelForKey(context, spec.labelKey)} ready. Tap Play.'),
            ),
          );
        },
      ),
  ];
}

String _labelForKey(BuildContext context, String key) {
  final l10n = context.l10n;
  switch (key) {
    case 'neuralVoiceEnglishUs':
      return l10n.neuralVoiceEnglishUs;
    case 'neuralVoiceEnglishUk':
      return l10n.neuralVoiceEnglishUk;
    case 'neuralVoiceEnglishUsAmy':
      return l10n.neuralVoiceEnglishUsAmy;
    case 'neuralVoiceEnglishUsLessac':
      return l10n.neuralVoiceEnglishUsLessac;
    case 'neuralVoiceEnglishUsJoe':
      return l10n.neuralVoiceEnglishUsJoe;
    case 'neuralVoiceEnglishUkAlba':
      return l10n.neuralVoiceEnglishUkAlba;
    case 'neuralVoiceEnglishUkCori':
      return l10n.neuralVoiceEnglishUkCori;
    case 'neuralVoiceEnglishUkAlan':
      return l10n.neuralVoiceEnglishUkAlan;
    case 'neuralVoiceTamil':
      return l10n.neuralVoiceTamil;
    default:
      return key;
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              ),
        ),
        Text(
          subtitle,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }
}

class _OfflineVoiceTile extends StatelessWidget {
  const _OfflineVoiceTile({
    required this.spec,
    required this.status,
    required this.label,
    required this.selected,
    required this.available,
    required this.onSelect,
    required this.onDownload,
  });
  final NeuralVoiceSpec spec;
  final DownloadedVoiceStatus status;
  final String label;
  final bool selected;

  /// null = not checked yet, true = HEAD ok, false = not reachable.
  final bool? available;

  final VoidCallback onSelect;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = neuralVoiceSizeLabel(spec.size);

    switch (status.status) {
      case NeuralVoiceStatus.downloading:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: Spacing.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.downloading, size: 20),
                  const SizedBox(width: Spacing.sm),
                  Expanded(
                    child: Text(
                      '$label • ${(status.progress * 100).round()}%',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Spacing.xs),
              LinearProgressIndicator(value: status.progress),
            ],
          ),
        );

      case NeuralVoiceStatus.error:
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.error_outline, size: 20),
          title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            status.error ?? 'Download failed',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: TextButton(
            onPressed: onDownload,
            child: const Text('Retry'),
          ),
        );

      case NeuralVoiceStatus.downloaded:
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.offline_pin_outlined),
          title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('$size • available offline'),
          selected: selected,
          trailing: selected
              ? Icon(Icons.check, color: scheme.primary)
              : null,
          onTap: onSelect,
        );

      case NeuralVoiceStatus.notDownloaded:
        if (available == false) {
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.offline_pin_outlined),
            title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: const Text('Not available'),
            enabled: false,
          );
        }
        if (available == null) {
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.offline_pin_outlined),
            title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('$size • checking availability…'),
          );
        }
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.offline_pin_outlined),
          title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('$size • download once for offline reading'),
          trailing: FilledButton.tonal(
            onPressed: onDownload,
            child: const Text('Download'),
          ),
          onTap: onDownload,
        );
    }
  }
}
