import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../services/settings_controller.dart';
import '../common/system_actions.dart';
import 'cloud_voice_settings_sheet.dart';
import 'unified_voice_sheet.dart';

/// Explains how to install a system TTS voice and offers shortcuts into the
/// relevant Android settings screens.
Future<void> showVoiceInstallSheet(
  BuildContext context, {
  String? languageName,
  String? languageCode,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final l10n = sheetContext.l10n;
      final theme = Theme.of(sheetContext);
      final scheme = theme.colorScheme;

      void closeThenLaunch(SystemIntent intent) {
        Navigator.of(sheetContext).pop();
        unawaited(launchSystemIntent(context, intent));
      }

      void closeThenShowCloudSettings() {
        Navigator.of(sheetContext).pop();
        unawaited(showCloudVoiceSettings(context));
      }

      void closeThenShowUnifiedVoices() {
        var pickerLanguage = languageCode ?? '';
        if (pickerLanguage.isEmpty) {
          final controller = sheetContext.read<SettingsController>();
          pickerLanguage = controller.recentLanguages.isNotEmpty
              ? controller.recentLanguages.first
              : controller.appLocaleCode.isNotEmpty
                  ? controller.appLocaleCode
                  : 'en';
        }
        Navigator.of(sheetContext).pop();
        unawaited(
          showUnifiedVoiceSheet(context, languageCode: pickerLanguage),
        );
      }

      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Spacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      languageName == null
                          ? l10n.installVoiceData
                          : l10n.installVoiceDialogTitle(languageName),
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: l10n.close,
                    onPressed: () => Navigator.of(sheetContext).pop(),
                  ),
                ],
              ),
              const SizedBox(height: Spacing.sm),
              Text(
                languageName == null
                    ? l10n.welcomeVoicesBody
                    : l10n.installVoiceDialogBody(languageName),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: Spacing.md),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.download_outlined),
                title: Text(l10n.installVoiceData),
                onTap: () => closeThenLaunch(SystemIntent.installVoiceData),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.settings_voice_outlined),
                title: Text(l10n.openTtsSettings),
                onTap: () => closeThenLaunch(SystemIntent.ttsSettings),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.settings_outlined),
                title: Text(l10n.openSystemSettings),
                onTap: () => closeThenLaunch(SystemIntent.systemSettings),
              ),
              const Divider(),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.offline_pin_outlined),
                title: Text(l10n.downloadOfflineVoice),
                subtitle: Text(l10n.cloudVoiceBundledSectionSubtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: closeThenShowUnifiedVoices,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cloud_outlined),
                title: Text(l10n.cloudVoiceOption),
                subtitle: Text(l10n.cloudVoiceOptionSubtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: closeThenShowCloudSettings,
              ),
            ],
          ),
        ),
      );
    },
  );
}
