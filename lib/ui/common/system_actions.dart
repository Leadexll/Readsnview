import 'package:flutter/material.dart';

import '../../core/l10n.dart';
import '../../services/system_settings.dart';

enum SystemIntent {
  installVoiceData,
  ttsSettings,
  systemSettings,
}

Future<void> launchSystemIntent(
  BuildContext context,
  SystemIntent intent,
) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final pending = switch (intent) {
    SystemIntent.installVoiceData => SystemSettings.openInstallVoiceData(),
    SystemIntent.ttsSettings => SystemSettings.openTtsSettings(),
    SystemIntent.systemSettings => SystemSettings.openSystemSettings(),
  };
  final result = await pending;
  if (!context.mounted) return;
  final opened =
      result == 'install' || result == 'tts_settings' || result == 'settings';
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        opened ? l10n.installVoiceOpened : l10n.installVoiceUnavailable,
      ),
    ),
  );
}
