import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../services/cloud_tts_provider.dart';
import '../../services/cloud_voice_settings.dart';
import '../../services/language_names.dart';
import '../../services/neural_voice_manifest.dart';
import '../../services/neural_voice_store.dart';
import '../../services/settings_controller.dart';
import '../../services/tts_service.dart';
import 'cloud_voice_settings_sheet.dart';
import 'voice_picker_sheet.dart';

/// Offline voices are downloaded on first use. English male voices come from
/// separate Piper models; Tamil has one. Config lives in
/// lib/services/neural_voice_manifest.dart.

/// Unified voice picker:
///   1. Google Cloud voices (any language, searchable) — requires API key.
///   2. Offline neural voices (English/Tamil, downloaded on first use).
///   3. System voices.
Future<void> showUnifiedVoiceSheet(
  BuildContext context, {
  required String languageCode,
}) async {
  final code = languageSubtag(languageCode);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final settings = ctx.read<SettingsController>();
      final cloudSettings = ctx.read<CloudVoiceSettings>();
      final tts = ctx.read<TtsService>();
      final voiceStore = ctx.watch<NeuralVoiceStore>();
      final l10n = ctx.l10n;
      final maxHeight = MediaQuery.sizeOf(ctx).height * 0.85;

      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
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

                // ---- Google Cloud voices ----
                _SectionHeader(
                  title: l10n.cloudVoiceSectionTitle,
                  subtitle: l10n.cloudVoiceSectionSubtitle,
                ),
                const SizedBox(height: Spacing.sm),
                if (cloudSettings.isGoogleConfigured)
                  Flexible(
                    child: _CloudVoicesSection(
                      initialLanguageCode: code,
                      currentVoice: settings.selectedCloudVoiceFor(code),
                      onVoiceSelected: (voice, locale) async {
                        await settings.setCloudVoiceFor(
                          code,
                          voice.name,
                          locale: locale,
                        );
                        tts.configureCloudVoice(
                          languageCode: code,
                          voiceName: voice.name,
                          providerId: 'google',
                          languageLocale: locale,
                        );
                        tts.disableNeural();
                        if (context.mounted) {
                          Navigator.of(context).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(l10n.voiceUpdated)),
                          );
                        }
                      },
                    ),
                  )
                else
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

                const Divider(height: Spacing.lg),

                // ---- Offline neural voices (English / Tamil) ----
                _SectionHeader(
                  title: l10n.cloudVoiceBundledSectionTitle,
                  subtitle: l10n.cloudVoiceBundledSectionSubtitle,
                ),
                const SizedBox(height: Spacing.sm),
                if (code == 'en' || code == 'ta') ...[
                  for (final spec in voiceStore.voicesForLanguage(code))
                    _OfflineVoiceTile(
                      spec: spec,
                      status: voiceStore.statusOf(spec.id),
                      label: _labelForKey(context, spec.labelKey),
                      selected: !settings.isUsingCloudVoice(code) &&
                          settings.neuralVoiceSidFor(code) ==
                              TtsService.neuralSidForVoiceId(spec.id),
                      onSelect: () async {
                        Navigator.of(context).pop();
                        final sid = TtsService.neuralSidForVoiceId(spec.id);
                        await settings.setNeuralVoiceSid(code, sid);
                        await settings.clearCloudVoiceFor(code);
                        tts.configureNeural(languageCode: code, sid: sid);
                        tts.disableCloudVoice();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(l10n.voiceUpdated)),
                        );
                      },
                      onDownload: () async {
                        await voiceStore.download(spec.id);
                        if (!context.mounted) return;
                        final sid = TtsService.neuralSidForVoiceId(spec.id);
                        await settings.setNeuralVoiceSid(code, sid);
                        await settings.clearCloudVoiceFor(code);
                        tts.configureNeural(languageCode: code, sid: sid);
                        tts.disableCloudVoice();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('${_labelForKey(context, spec.labelKey)} ready. Tap Play.'),
                          ),
                        );
                      },
                    ),
                ] else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: Spacing.xs),
                    child: Text(
                      'Offline voices are for English and Tamil. '
                      'Use Google Cloud for this language.',
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                          ),
                    ),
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
                    tts.disableCloudVoice();
                    await showVoicePicker(context, initialLanguageCode: code);
                  },
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

String _labelForKey(BuildContext context, String key) {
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

/// Google Cloud voices: searchable language dropdown + searchable voice list.
class _CloudVoicesSection extends StatefulWidget {
  const _CloudVoicesSection({
    required this.initialLanguageCode,
    required this.currentVoice,
    required this.onVoiceSelected,
  });

  final String initialLanguageCode;
  final String? currentVoice;
  final void Function(CloudVoice voice, String locale) onVoiceSelected;

  @override
  State<_CloudVoicesSection> createState() => _CloudVoicesSectionState();
}

class _CloudVoicesSectionState extends State<_CloudVoicesSection> {
  List<CloudVoice> _allVoices = const [];
  bool _loading = true;
  String? _error;

  // Language selection state.
  String? _selectedLanguage; // full code, e.g. "hi-IN"
  String _languageQuery = '';

  // Voice search state.
  String _voiceQuery = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _fetch());
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tts = context.read<TtsService>();
      final voices = await tts.listCloudVoices();
      if (!mounted) return;
      setState(() {
        _allVoices = voices;
        _loading = false;
        _selectedLanguage = _resolveInitialLanguage(voices);
      });
    } catch (e) {
      debugPrint('cloud voices fetch error: $e');
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  String? _resolveInitialLanguage(List<CloudVoice> voices) {
    final wanted = widget.initialLanguageCode.toLowerCase();
    String? bySubtag;
    String? first;
    for (final v in voices) {
      final lang = v.languageCode;
      first ??= lang;
      if (lang.toLowerCase() == wanted ||
          lang.toLowerCase().startsWith('$wanted-')) {
        bySubtag = lang;
        break;
      }
    }
    return bySubtag ?? first;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(Spacing.md),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Spacing.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: Spacing.sm),
            Text(
              _error!,
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Spacing.sm),
            FilledButton.tonal(onPressed: _fetch, child: Text(l10n.retry)),
          ],
        ),
      );
    }
    if (_allVoices.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Spacing.sm),
        child: Text(
          'No voices returned by Google. This usually means the API key is '
          'restricted (per-app/IP). It works in a browser? Open Google Cloud '
          'Console › APIs & Services › Credentials and lift/loosen the '
          'restriction on the key.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }

    final languages = _availableLanguages();
    final selectedLang = _selectedLanguage;
    final voices = selectedLang == null
        ? <CloudVoice>[]
        : _voicesFor(selectedLang);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Searchable language dropdown.
        TextField(
          onChanged: (v) => setState(() => _languageQuery = v),
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search, size: 20),
            hintText: 'Search languages (e.g. Hindi, Tamil, English)',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: Spacing.xs),
        SizedBox(
          height: 160,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final entry in languages)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.language, size: 20),
                  title: Text(
                    '${entry.name} — ${entry.code}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: entry.code == selectedLang
                      ? Icon(Icons.check,
                          color: Theme.of(context).colorScheme.primary)
                      : Text('${entry.voiceCount}'),
                  onTap: () =>
                      setState(() {
                        _selectedLanguage = entry.code;
                        _voiceQuery = '';
                      }),
                ),
              if (languages.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(Spacing.md),
                  child: Text('No languages match your search.'),
                ),
            ],
          ),
        ),

        if (selectedLang != null) ...[
          const Divider(),
          TextField(
            onChanged: (v) => setState(() => _voiceQuery = v),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 20),
              hintText: 'Search voices…',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: Spacing.xs),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final voice in voices)
                  _CloudVoiceTile(
                    voice: voice,
                    isSelected:
                        widget.currentVoice != null &&
                        voice.name == widget.currentVoice &&
                        voice.languageCode == selectedLang,
                    onTap: () => widget.onVoiceSelected(voice, selectedLang),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  List<_CloudLanguage> _availableLanguages() {
    final byCode = <String, List<CloudVoice>>{};
    for (final v in _allVoices) {
      byCode.putIfAbsent(v.languageCode, () => []).add(v);
    }
    final query = _languageQuery.trim().toLowerCase();
    final result = <_CloudLanguage>[];
    byCode.forEach((code, voices) {
      final name = _languageDisplayName(code);
      final haystack = '$code $name'.toLowerCase();
      if (query.isNotEmpty && !haystack.contains(query)) return;
      result.add(_CloudLanguage(code: code, name: name, voiceCount: voices.length));
    });
    result.sort((a, b) {
      final byName = a.name.compareTo(b.name);
      return byName != 0 ? byName : a.code.compareTo(b.code);
    });
    return result;
  }

  List<CloudVoice> _voicesFor(String languageCode) {
    final query = _voiceQuery.trim().toLowerCase();
    return _allVoices
        .where((v) {
          if (v.languageCode != languageCode) return false;
          if (query.isEmpty) return true;
          return v.name.toLowerCase().contains(query);
        })
        .toList(growable: false);
  }

  String _languageDisplayName(String code) {
    final names = languageNamesFor(languageSubtag(code));
    return names.english.isEmpty ? code : names.english;
  }
}

class _CloudLanguage {
  const _CloudLanguage({
    required this.code,
    required this.name,
    required this.voiceCount,
  });

  final String code;
  final String name;
  final int voiceCount;
}

class _CloudVoiceTile extends StatelessWidget {
  const _CloudVoiceTile({
    required this.voice,
    required this.isSelected,
    required this.onTap,
  });

  final CloudVoice voice;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final display = _displayName(voice.name);
    final family = _familyTag(voice.name);
    final gender = _genderLabel(voice.ssmlGender);
    final subtitle = [family, gender]
        .where((s) => s.isNotEmpty)
        .join(' • ');

    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.cloud_outlined, size: 20),
      title: Text(display, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: isSelected
          ? Icon(Icons.check, color: scheme.primary)
          : null,
      selected: isSelected,
      onTap: onTap,
    );
  }

  String _displayName(String name) {
    final parts = name.split('-');
    if (parts.length > 2) return parts.sublist(2).join('-');
    return name;
  }

  String _familyTag(String name) {
    const families = <String>[
      'Chirp3-HD',
      'Neural2',
      'WaveNet',
      'Studio',
      'Standard',
      'Custom',
      'Journal',
    ];
    for (final f in families) {
      if (name.contains(f)) return f;
    }
    return '';
  }

  String _genderLabel(String gender) {
    switch (gender.toUpperCase()) {
      case 'MALE':
        return 'Male';
      case 'FEMALE':
        return 'Female';
      case 'NEUTRAL':
        return 'Neutral';
      default:
        return '';
    }
  }
}

class _OfflineVoiceTile extends StatelessWidget {
  const _OfflineVoiceTile({
    required this.spec,
    required this.status,
    required this.label,
    required this.selected,
    required this.onSelect,
    required this.onDownload,
  });

  final NeuralVoiceSpec spec;
  final DownloadedVoiceStatus status;
  final String label;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = neuralVoiceSizeLabel(spec.onnx.size);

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