import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../services/cloud_voice_settings.dart';
import '../../services/tts_service.dart';

/// Sheet for configuring cloud TTS API keys.
Future<void> showCloudVoiceSettings(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => const _CloudVoiceSettingsSheet(),
  );
}

class _CloudVoiceSettingsSheet extends StatefulWidget {
  const _CloudVoiceSettingsSheet();

  @override
  State<_CloudVoiceSettingsSheet> createState() =>
      _CloudVoiceSettingsSheetState();
}

class _CloudVoiceSettingsSheetState extends State<_CloudVoiceSettingsSheet> {
  late final TextEditingController _googleKeyController;
  bool _obscureKey = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final settings = context.read<CloudVoiceSettings>();
    _googleKeyController = TextEditingController(
      text: settings.googleApiKey ?? '',
    );
  }

  @override
  void dispose() {
    _googleKeyController.dispose();
    super.dispose();
  }

  Future<void> _saveGoogleKey() async {
    final settings = context.read<CloudVoiceSettings>();
    final tts = context.read<TtsService>();
    final key = _googleKeyController.text.trim();

    setState(() => _isSaving = true);
    try {
      final stored = key.isEmpty ? null : key;
      await settings.setGoogleApiKey(stored);
      tts.updateCloudApiKey(stored);
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              key.isEmpty
                  ? context.l10n.cloudVoiceKeyRemoved
                  : context.l10n.cloudVoiceKeySaved,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          Spacing.lg,
          Spacing.md,
          Spacing.lg,
          MediaQuery.of(context).viewInsets.bottom + Spacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.cloudVoiceSettingsTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: Spacing.sm),
            Text(
              l10n.cloudVoiceSettingsDescription,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: Spacing.lg),

            // Google Cloud TTS section
            _ProviderCard(
              providerName: 'Google Cloud Text-to-Speech',
              providerDescription: l10n.cloudVoiceGoogleDescription,
              isConfigured:
                  context.watch<CloudVoiceSettings>().isGoogleConfigured,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _googleKeyController,
                    obscureText: _obscureKey,
                    decoration: InputDecoration(
                      labelText: l10n.cloudVoiceApiKeyLabel,
                      hintText: 'AIza...',
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureKey ? Icons.visibility : Icons.visibility_off,
                        ),
                        onPressed: () =>
                            setState(() => _obscureKey = !_obscureKey),
                      ),
                    ),
                  ),
                  const SizedBox(height: Spacing.sm),
                  FilledButton(
                    onPressed: _isSaving ? null : _saveGoogleKey,
                    child: _isSaving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(l10n.save),
                  ),
                ],
              ),
            ),

            const SizedBox(height: Spacing.md),
            Text(
              l10n.cloudVoiceSecurityNote,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({
    required this.providerName,
    required this.providerDescription,
    required this.isConfigured,
    required this.child,
  });

  final String providerName;
  final String providerDescription;
  final bool isConfigured;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  isConfigured
                      ? Icons.check_circle
                      : Icons.circle_outlined,
                  color: isConfigured ? scheme.primary : scheme.outline,
                ),
                const SizedBox(width: Spacing.sm),
                Expanded(
                  child: Text(
                    providerName,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: Spacing.xs),
            Text(
              providerDescription,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: Spacing.md),
            child,
          ],
        ),
      ),
    );
  }
}