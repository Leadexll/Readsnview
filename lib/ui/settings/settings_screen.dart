import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/debug_log.dart';
import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../services/settings_controller.dart';
import '../common/system_actions.dart';
import '../onboarding/welcome_screen.dart';
import '../voices/voice_install_sheet.dart';
import '../voices/unified_voice_sheet.dart';
import '../voices/voice_picker_sheet.dart';
import 'debug_log_screen.dart';
import 'manage_voice_downloads_screen.dart';
import 'pronunciation_dictionary_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = context.watch<SettingsController>();
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: Spacing.xl),
        children: [
          // --------------------------------------------------------------------
          // Debug‑log maintenance (quick access)
          // --------------------------------------------------------------------
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Clear debug log'),
            subtitle: const Text('Delete the app’s internal log file'),
            onTap: () async {
              await log.clear();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Log cleared')),
              );
            },
          ),
          _SectionHeader(title: l10n.readingSection),
          SwitchListTile(
            title: const Text('Safe reader'),
            subtitle: const Text(
                'Plain text fallback for EPUB, DOCX, TXT, HTML and MOBI'),
            value: settings.useSafeReader,
            onChanged: (v) => settings.setUseSafeReader(v),
          ),
          SwitchListTile(
            title: const Text('Force OCR for Tamil PDFs'),
            subtitle: const Text(
                'Ignore the PDF text layer and OCR every Tamil page '
                '(slower; for books that read as gibberish)'),
            value: settings.forceTamilOcr,
            onChanged: (v) => settings.setForceTamilOcr(v),
          ),
          ListTile(
            leading: const Icon(Icons.record_voice_over_outlined),
            title: Text(l10n.phoneVoicesTile),
            subtitle: Text(l10n.phoneVoicesSubtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showVoicePicker(context),
          ),
          ListTile(
            leading: const Icon(Icons.headphones_outlined),
            title: Text(l10n.chooseVoiceTitle),
            subtitle: Text(l10n.chooseVoiceTileSubtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              final code = settings.recentLanguages.isNotEmpty
                  ? settings.recentLanguages.first
                  : settings.appLocaleCode.isNotEmpty
                      ? settings.appLocaleCode
                      : 'en';
              unawaited(showUnifiedVoiceSheet(context, languageCode: code));
            },
          ),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: Text(l10n.installVoiceData),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showVoiceInstallSheet(context),
          ),
          ListTile(
            leading: const Icon(Icons.folder_delete_outlined),
            title: const Text('Manage voice downloads'),
            subtitle: const Text('See and delete offline voices'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ManageVoiceDownloadsScreen(),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.settings_voice_outlined),
            title: Text(l10n.openTtsSettings),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              unawaited(launchSystemIntent(context, SystemIntent.ttsSettings));
            },
          ),
          ListTile(
            leading: const Icon(Icons.translate),
            title: Text(l10n.pronunciationDictionaryTitle),
            subtitle: Text(l10n.pronunciationDictionarySubtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PronunciationDictionaryScreen(),
                ),
              );
            },
          ),
          _SectionHeader(title: l10n.languageSection),
          _LanguageTile(
            title: l10n.languageSystem,
            selected: settings.appLocaleCode.isEmpty,
            onTap: () {
              unawaited(settings.setAppLocale(''));
            },
          ),
          _LanguageTile(
            title: l10n.languageEnglish,
            selected: settings.appLocaleCode == 'en',
            onTap: () {
              unawaited(settings.setAppLocale('en'));
            },
          ),
          _LanguageTile(
            title: l10n.languageTamil,
            selected: settings.appLocaleCode == 'ta',
            onTap: () {
              unawaited(settings.setAppLocale('ta'));
            },
          ),
          _SectionHeader(title: l10n.helpSection),
          ListTile(
            leading: const Icon(Icons.bug_report_outlined),
            title: const Text('Debug log'),
            subtitle: const Text('View app logs, errors, and diagnostics'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const DebugLogScreen(),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.help_outline),
            title: Text(l10n.helpWelcomeTile),
            subtitle: Text(l10n.helpWelcomeSubtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const WelcomeScreen(isFirstRun: false),
                ),
              );
            },
          ),
          const _SectionHeader(title: 'About'),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: Spacing.md),
            child: Text(
              'Offline voices: Piper (sherpa-onnx). '
              'English US/UK — rhasspy/piper-voices. '
              'Tamil — AI4Bharat Rasa, CC-BY-4.0.',
              style: TextStyle(color: Color(0xFF666666)),
            ),
          ),
          const SizedBox(height: Spacing.sm),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.md),
            child: Text(
              l10n.appTitle,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          Spacing.md, Spacing.lg, Spacing.md, Spacing.xs),
      child: Text(
        title,
        style: theme.textTheme.labelLarge
            ?.copyWith(color: theme.colorScheme.primary),
      ),
    );
  }
}

class _LanguageTile extends StatelessWidget {
  const _LanguageTile({
    required this.title,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      title: Text(title),
      selected: selected,
      trailing:
          selected ? Icon(Icons.check, color: scheme.primary) : null,
      onTap: onTap,
    );
  }
}
