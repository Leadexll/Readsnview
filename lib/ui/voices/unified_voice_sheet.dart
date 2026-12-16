import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../services/cloud_voice_settings.dart';
import '../../services/language_names.dart';
import '../../services/settings_controller.dart';
import '../../services/tts_service.dart';
import 'cloud_voice_settings_sheet.dart';
import 'voice_picker_sheet.dart';

/// Bundled offline neural voices.
///
/// English: two male voices (US Michael, UK George). Tamil: one female voice.
/// Both run fully offline — no system voice is required.
const _neuralVoices = <String, List<(int sid, String key)>>{
  'en': [(6, 'neuralVoiceEnglishUs'), (9, 'neuralVoiceEnglishUk')],
  'ta': [(0, 'neuralVoiceTamil')],
};

/// Cloud voice options (Google Cloud TTS).
const _cloudVoices = <String, List<(String voiceName, String key)>>{
  'en-US': [('en-US-Neural2-A', 'neuralVoiceEnglishUs')],
  'en-GB': [('en-GB-Neural2-A', 'neuralVoiceEnglishUk')],
  'ta-IN': [('ta-IN-Standard-A', 'neuralVoiceTamil')],
};

/// Unified voice picker showing cloud voices at top, bundled below.
Future<void> showUnifiedVoiceSheet(
  BuildContext context, {
  required String languageCode,
}) async {
  final code = languageSubtag(languageCode);
  if (code != 'en' && code != 'ta') {
    await showVoicePicker(context, initialLanguageCode: languageCode);
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final settings = ctx.read<SettingsController>();
      final cloudSettings = ctx.read<CloudVoiceSettings>();
      final tts = ctx.read<TtsService>();
      final l10n = ctx.l10n;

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
              const SizedBox(height: Spacing.md),

              // Cloud voices section (at top)
              _SectionHeader(
                title: l10n.cloudVoiceSectionTitle,
                subtitle: l10n.cloudVoiceSectionSubtitle,
              ),
              const SizedBox(height: Spacing.sm),
              if (cloudSettings.isGoogleConfigured) ...[
                for (final entry in _cloudVoices.entries)
                  if (entry.key.startsWith(code))
                    for (final (voiceName, key) in entry.value)
                      _CloudVoiceTile(
                        voiceName: voiceName,
                        label: _getVoiceLabel(ctx, key),
                        provider: 'Google Cloud TTS',
                        isSelected:
                            settings.selectedCloudVoiceFor(code) == voiceName,
                        onTap: () async {
                          Navigator.of(ctx).pop();
                          await settings.setCloudVoiceFor(code, voiceName);
                          tts.configureCloudVoice(
                            languageCode: code,
                            voiceName: voiceName,
                            providerId: 'google',
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(l10n.voiceUpdated)),
                          );
                        },
                      ),
              ] else ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.cloud_outlined),
                  title: Text(l10n.configureCloudVoices),
                  subtitle: Text(l10n.cloudVoiceSectionSubtitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await showCloudVoiceSettings(context);
                  },
                ),
              ],

              const Divider(height: Spacing.lg),

              // Bundled offline voices section
              _SectionHeader(
                title: l10n.cloudVoiceBundledSectionTitle,
                subtitle: l10n.cloudVoiceBundledSectionSubtitle,
              ),
              const SizedBox(height: Spacing.sm),
              // code is 'en' or 'ta' here (guarded above), so the list exists.
              for (final (sid, key) in _neuralVoices[code]!)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_getVoiceLabel(ctx, key)),
                  selected: settings.neuralVoiceSidFor(code) == sid &&
                      !settings.isUsingCloudVoice(code),
                  trailing: settings.neuralVoiceSidFor(code) == sid &&
                          !settings.isUsingCloudVoice(code)
                      ? Icon(Icons.check,
                          color: Theme.of(ctx).colorScheme.primary)
                      : null,
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await settings.setNeuralVoiceSid(code, sid);
                    await settings.clearCloudVoiceFor(code);
                    tts.configureNeural(languageCode: code, sid: sid);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l10n.voiceUpdated)),
                    );
                  },
                ),

              const Divider(),

              // System voice option
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.phone_android_outlined),
                title: Text(l10n.useSystemVoiceInstead),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  tts.disableNeural();
                  await showVoicePicker(context,
                      initialLanguageCode: languageCode);
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

String _getVoiceLabel(BuildContext context, String key) {
  final l10n = context.l10n;
  switch (key) {
    case 'neuralVoiceEnglishUs':
      return l10n.neuralVoiceEnglishUs;
    case 'neuralVoiceEnglishUk':
      return l10n.neuralVoiceEnglishUk;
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

class _CloudVoiceTile extends StatelessWidget {
  const _CloudVoiceTile({
    required this.voiceName,
    required this.label,
    required this.provider,
    required this.isSelected,
    required this.onTap,
  });

  final String voiceName;
  final String label;
  final String provider;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.cloud_outlined),
      title: Text(label),
      subtitle: Text(provider),
      selected: isSelected,
      trailing: isSelected
          ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary)
          : null,
      onTap: onTap,
    );
  }
}