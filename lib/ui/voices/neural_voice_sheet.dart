import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../services/language_names.dart';
import '../../services/settings_controller.dart';
import '../../services/tts_service.dart';
import 'voice_picker_sheet.dart';

/// Bundled offline neural voices.
///
/// English: two male voices (US Michael, UK George). Tamil: one female voice.
/// Both run fully offline — no system voice is required.
const _neuralVoices = <String, List<(int sid, String key)>>{
  'en': [(6, 'neuralVoiceEnglishUs'), (9, 'neuralVoiceEnglishUk')],
  'ta': [(0, 'neuralVoiceTamil')],
};

Future<void> showNeuralVoiceSheet(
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
      final tts = ctx.read<TtsService>();
      final l10n = ctx.l10n;
      final voices = _neuralVoices[code] ?? const [];
      final current = settings.neuralVoiceSidFor(code);

      String labelFor(String key) {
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

      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.neuralVoiceTitle,
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              for (final (sid, key) in voices)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(labelFor(key)),
                  selected: current == sid,
                  trailing: current == sid
                      ? Icon(Icons.check,
                          color: Theme.of(ctx).colorScheme.primary)
                      : null,
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await settings.setNeuralVoiceSid(code, sid);
                    tts.configureNeural(language: code, sid: sid);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l10n.voiceUpdated)),
                    );
                  },
                ),
              const Divider(),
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
