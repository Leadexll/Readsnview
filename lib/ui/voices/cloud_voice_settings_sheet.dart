import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../services/cloud_voice_settings.dart';
import '../../services/settings_controller.dart';
import '../../services/tts_service.dart';
import 'unified_voice_sheet.dart';

/// Sheet for configuring cloud TTS API keys.
///
/// [languageCode] is the language the voice picker should open on after a
/// successful save (via the SnackBar action); falls back to the most recent
/// language, then the app locale.
Future<void> showCloudVoiceSettings(
  BuildContext context, {
  String? languageCode,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _CloudVoiceSettingsSheet(languageCode: languageCode),
  );
}

class _CloudVoiceSettingsSheet extends StatefulWidget {
  const _CloudVoiceSettingsSheet({this.languageCode});

  final String? languageCode;

  @override
  State<_CloudVoiceSettingsSheet> createState() =>
      _CloudVoiceSettingsSheetState();
}

class _CloudVoiceSettingsSheetState extends State<_CloudVoiceSettingsSheet> {
  // Standard API keys ("AIza…", ~39 chars) are what Cloud Text-to-Speech
  // accepts. Since 2026-05-28 Google AI Studio only issues authorization
  // keys ("AQ…"), which Google restricts to the Gemini API — pasting one
  // here is therefore common, so accept the format syntactically, let the
  // Test call against Google be the judge, and warn the user (see
  // [_authKeyWarning]) instead of rejecting it with a misleading message.
  static final RegExp _keyPattern =
      RegExp(r'^(AIza[0-9A-Za-z\-_]{20,}|AQ\.?[0-9A-Za-z\-_]{20,})$');

  static bool _isAuthorizationKey(String key) => key.startsWith('AQ');

  static const String _authKeyWarning =
      'This looks like a Google AI Studio authorization (AQ) key. '
      'Authorization keys are restricted to the Gemini API and may be '
      'rejected by Cloud Text-to-Speech. For Cloud TTS, create a standard '
      'API key in the Google Cloud Console (APIs → Credentials → Create '
      'API key, restrict it to Cloud Text-to-Speech, and do not bind a '
      'service account) — it starts with "AIza…". Use Test API key to '
      'verify this key.';

  late final TextEditingController _googleKeyController;
  bool _obscureKey = true;
  bool _isSaving = false;
  bool _isTesting = false;
  String? _testResult;
  bool _testOk = false;

  /// A Google API key never contains whitespace; a paste often adds a hidden
  /// newline/space, which Google rejects with 400 API_KEY_INVALID.
  static String _sanitizeKey(String raw) =>
      raw.replaceAll(RegExp(r'\s'), '');

  @override
  void initState() {
    super.initState();
    final settings = context.read<CloudVoiceSettings>();
    _googleKeyController = TextEditingController(
      text: settings.googleApiKey ?? '',
    )..addListener(() {
        if (mounted) setState(() {});
      });
  }

  @override
  void dispose() {
    _googleKeyController.dispose();
    super.dispose();
  }

  Future<void> _saveGoogleKey() async {
    final settings = context.read<CloudVoiceSettings>();
    final tts = context.read<TtsService>();
    final key = _sanitizeKey(_googleKeyController.text);

    if (key.isNotEmpty && !_keyPattern.hasMatch(key)) {
      setState(() => _testResult = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "That doesn't look like a Google API key — a standard key "
            'starts with "AIza…" (~39 chars); Google AI Studio now issues '
            '"AQ…" authorization keys instead (Gemini API only). For Cloud '
            'Text-to-Speech, create a standard key in the Google Cloud '
            'Console. Please paste the key again.',
          ),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final stored = key.isEmpty ? null : key;
      await settings.setGoogleApiKey(stored);
      tts.updateCloudApiKey(stored);
      if (mounted) {
        // Capture everything the SnackBar action needs before popping —
        // this sheet's context is defunct afterwards.
        final navigator = Navigator.of(context);
        final messenger = ScaffoldMessenger.of(context);
        final l10n = context.l10n;
        var pickerLanguage = widget.languageCode ?? '';
        if (pickerLanguage.isEmpty) {
          final controller = context.read<SettingsController>();
          pickerLanguage = controller.recentLanguages.isNotEmpty
              ? controller.recentLanguages.first
              : controller.appLocaleCode.isNotEmpty
                  ? controller.appLocaleCode
                  : 'en';
        }
        Navigator.of(context).pop();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              key.isEmpty ? l10n.cloudVoiceKeyRemoved : l10n.cloudVoiceKeySaved,
            ),
            action: key.isEmpty
                ? null
                : SnackBarAction(
                    label: l10n.chooseVoiceAction,
                    onPressed: () => unawaited(
                      showUnifiedVoiceSheet(
                        navigator.context,
                        languageCode: pickerLanguage,
                      ),
                    ),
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

  Future<void> _testKey() async {
    final key = _sanitizeKey(_googleKeyController.text);
    if (key.isEmpty || !_keyPattern.hasMatch(key)) {
      setState(() {
        _testOk = false;
        _testResult =
            'Enter a valid key first — a standard key starts with "AIza…"; '
            'AI Studio "AQ…" keys are for the Gemini API and may fail here.';
      });
      return;
    }
    final tts = context.read<TtsService>();
    final settings = context.read<CloudVoiceSettings>();
    setState(() {
      _isTesting = true;
      _testResult = null;
    });
    try {
      tts.updateCloudApiKey(key);
      final voices = await tts.listCloudVoices();
      if (!mounted) return;
      await settings.setGoogleApiKey(key);
      if (!mounted) return;
      setState(() {
        _isTesting = false;
        _testOk = true;
        _testResult =
            'Connected — Google reports ${voices.length} voices. Key saved.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isTesting = false;
        _testOk = false;
        _testResult = '$e';
      });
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
                  if (_isAuthorizationKey(
                      _sanitizeKey(_googleKeyController.text)))
                    Padding(
                      padding: const EdgeInsets.only(top: Spacing.sm),
                      child: Text(
                        _authKeyWarning,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.error,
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
                  const SizedBox(height: Spacing.sm),
                  OutlinedButton.icon(
                    onPressed: _isTesting ? null : _testKey,
                    icon: _isTesting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_circle_outline, size: 20),
                    label: Text(_isTesting ? 'Testing…' : 'Test API key'),
                  ),
                  if (_testResult != null)
                    Padding(
                      padding: const EdgeInsets.only(top: Spacing.sm),
                      child: Text(
                        _testResult!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: _testOk
                                  ? scheme.primary
                                  : scheme.error,
                            ),
                      ),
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