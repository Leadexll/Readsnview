import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/debug_log.dart';
import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../services/cloud_tts_service.dart';
import '../../services/cloud_voice_settings.dart';
import '../../services/language_names.dart';
import '../../services/neural_voice_manifest.dart';
import '../../services/neural_voice_store.dart';
import '../../services/settings_controller.dart';
import '../../services/tts_service.dart';
import 'cloud_voice_settings_sheet.dart';
import 'voice_picker_sheet.dart';

/// First page of voice picking: just the current voice and one
/// "All voices" button. The full list (cloud + offline + system) opens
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

      final cloudVoice = settings.isUsingCloudVoice(code)
          ? settings.selectedCloudVoiceFor(code)
          : null;
      final String summary;
      if (cloudVoice != null) {
        summary = l10n.currentCloudVoice(cloudVoice);
      } else {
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
                  tts.disableCloudVoice();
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
      final cloudSettings = ctx.read<CloudVoiceSettings>();
      final tts = ctx.read<TtsService>();
      final voiceStore = ctx.watch<NeuralVoiceStore>();
      final cloudTtsService = ctx.read<CloudTtsService>();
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
                // The whole list scrolls as one page: cloud voices used to
                // be squeezed to zero height by the non-scrollable Column
                // and the Tamil voice at the bottom was unreachable.
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                // ---- Google Cloud voices ----
                _SectionHeader(
                  title: l10n.cloudVoiceSectionTitle,
                  subtitle: l10n.cloudVoiceSectionSubtitle,
                ),
                const SizedBox(height: Spacing.sm),
                if (cloudSettings.isGoogleConfigured ||
                    cloudTtsService.hasAnyProvider)
                  _CloudVoicesSection(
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
                      await showCloudVoiceSettings(context, languageCode: code);
                    },
                  ),

                const Divider(height: Spacing.lg),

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
                    tts.disableCloudVoice();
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
        selected: !settings.isUsingCloudVoice(code) &&
            code == spec.language &&
            settings.neuralVoiceSidFor(code) ==
                TtsService.neuralSidForVoiceId(spec.id),
        onSelect: () async {
          Navigator.of(context).pop();
          final sid = TtsService.neuralSidForVoiceId(spec.id);
          await settings.setNeuralVoiceSid(spec.language, sid);
          await settings.clearCloudVoiceFor(spec.language);
          tts.configureNeural(languageCode: spec.language, sid: sid);
          tts.disableCloudVoice();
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
          await settings.clearCloudVoiceFor(spec.language);
          tts.configureNeural(languageCode: spec.language, sid: sid);
          tts.disableCloudVoice();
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

// --------------------------------------------------------
// Cloud voices section
// --------------------------------------------------------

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
  int _statusCode = 0;

  String? _selectedLanguage;
  String _languageQuery = '';
  String _voiceQuery = '';
  String? _playingSampleVoice;
  final Map<String, String> _sampleErrors = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _fetch());
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
      _statusCode = 0;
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
      final message = '$e';
      final code = _extractStatusCode(message);
      if (!mounted) return;
      setState(() {
        _error = message;
        _statusCode = code;
        _loading = false;
      });
    }
  }

  int _extractStatusCode(String message) {
    final match = RegExp(r'(\d{3})').firstMatch(message);
    return match != null ? int.tryParse(match.group(1)!) ?? 0 : 0;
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
      result.add(
          _CloudLanguage(code: code, name: name, voiceCount: voices.length));
    });
    result.sort((a, b) {
      final byName = a.name.compareTo(b.name);
      return byName != 0 ? byName : a.code.compareTo(b.code);
    });
    return result;
  }

  String _languageDisplayName(String code) {
    final names = languageNamesFor(languageSubtag(code));
    return names.english.isEmpty ? code : names.english;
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

  /// Group voices by quality tier (Neural2 → WaveNet → Standard → …).
  List<_VoiceGroup> _groupedVoices(List<CloudVoice> voices) {
    final tiers = <String, List<CloudVoice>>{};
    for (final v in voices) {
      final tag = _familyTag(v.name);
      final key = tag.isNotEmpty ? tag : 'Other';
      tiers.putIfAbsent(key, () => []).add(v);
    }
    final ordered = <String>[
      'Chirp3-HD',
      'Neural2',
      'WaveNet',
      'Studio',
      'Standard',
      'Custom',
      'Journal',
      'Other',
    ];
    final result = <_VoiceGroup>[];
    for (final tier in ordered) {
      final list = tiers[tier];
      if (list != null && list.isNotEmpty) {
        result.add(_VoiceGroup(label: tier, voices: list));
        tiers.remove(tier);
      }
    }
    for (final entry in tiers.entries) {
      result.add(_VoiceGroup(label: entry.key, voices: entry.value));
    }
    return result;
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

  Future<void> _playSample(String voiceName, String languageCode) async {
    setState(() {
      _playingSampleVoice = voiceName;
      _sampleErrors.remove(voiceName);
    });
    final tts = context.read<TtsService>();
    final err = await tts.playCloudSample(
      voiceName: voiceName,
      languageCode: languageCode,
    );
    if (!mounted) return;
    setState(() {
      if (_playingSampleVoice == voiceName) {
        _playingSampleVoice = null;
      }
      if (err != null) {
        _sampleErrors[voiceName] = err;
      }
    });
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;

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
            Icon(Icons.error_outline,
                color: Theme.of(context).colorScheme.error),
            const SizedBox(height: Spacing.sm),
            Text(
              _error!,
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Spacing.sm),
            FilledButton.tonal(
                onPressed: _fetch, child: Text(l10n.retry)),
          ],
        ),
      );
    }
    if (_allVoices.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Spacing.sm),
        child: Text(
          'No voices returned by Google. '
          '${_statusCode > 0 ? 'HTTP $_statusCode. ' : ''}'
          'This usually means the API key is restricted (per-app/IP). '
          'Open Google Cloud Console › APIs & Services › Credentials '
          'and lift/loosen the restriction on the key.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }

    final languages = _availableLanguages();
    final selectedLang = _selectedLanguage;
    final voices = selectedLang == null ? <CloudVoice>[] : _voicesFor(selectedLang);
    final groups = _groupedVoices(voices);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Language search
        TextField(
          onChanged: (v) => setState(() => _languageQuery = v),
          decoration: const InputDecoration(
            isDense: true,
            prefixIcon: Icon(Icons.search, size: 20),
            hintText: 'Search languages (e.g. Tamil, English, Hindi)',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: Spacing.xs),
        // Language dropdown
        SizedBox(
          height: 140,
          child: ListView(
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
                      ? Icon(Icons.check, color: scheme.primary)
                      : Text('${entry.voiceCount}'),
                  onTap: () => setState(() {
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
          // Voice search
          TextField(
            onChanged: (v) => setState(() => _voiceQuery = v),
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search, size: 20),
              hintText: 'Search voices…',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: Spacing.xs),
          // Voice list grouped by quality. Shrink-wrapped: this section
          // lives inside the all-voices page's SingleChildScrollView.
          ListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
              children: [
                if (voices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(Spacing.md),
                    child: Text('No voices match your search.'),
                  )
                else
                  for (final group in groups) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: Spacing.xs),
                      child: Text(
                        '${group.label}  ·  ${group.voices.length}',
                        style: Theme.of(context)
                            .textTheme
                            .labelMedium
                            ?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                    for (final voice in group.voices)
                      _CloudVoiceTile(
                        voice: voice,
                        isSelected: widget.currentVoice != null &&
                            voice.name == widget.currentVoice &&
                            voice.languageCode == selectedLang,
                        playingSample: _playingSampleVoice == voice.name,
                        sampleError: _sampleErrors[voice.name],
                        onTap: () =>
                            widget.onVoiceSelected(voice, selectedLang),
                        onPlaySample: () =>
                            _playSample(voice.name, selectedLang),
                      ),
                  ],
              ],
            ),
        ],
      ],
    );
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

class _VoiceGroup {
  const _VoiceGroup({required this.label, required this.voices});
  final String label;
  final List<CloudVoice> voices;
}

class _CloudVoiceTile extends StatelessWidget {
  const _CloudVoiceTile({
    required this.voice,
    required this.isSelected,
    required this.playingSample,
    required this.sampleError,
    required this.onTap,
    required this.onPlaySample,
  });
  final CloudVoice voice;
  final bool isSelected;
  final bool playingSample;
  final String? sampleError;
  final VoidCallback onTap;
  final VoidCallback onPlaySample;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final display = _displayName(voice.name);
    final gender = _genderLabel(voice.ssmlGender);
    final quality = _qualityTag(voice.name);
    final subtitle = [quality, gender].where((s) => s.isNotEmpty).join(' • ');

    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.cloud_outlined, size: 20),
      title: Text(display, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (sampleError != null)
            IconButton(
              icon: Icon(Icons.error_outline, size: 18, color: scheme.error),
              tooltip: sampleError,
              onPressed: onPlaySample,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(
                  minWidth: 32, minHeight: 32),
            )
          else if (playingSample)
            const SizedBox(
                width: 16,
                height: 16,
                child:
                    CircularProgressIndicator(strokeWidth: 2))
          else
            IconButton(
              icon: const Icon(Icons.volume_up, size: 20),
              tooltip: 'Play sample',
              onPressed: onPlaySample,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(
                  minWidth: 32, minHeight: 32),
            ),
          if (isSelected) ...[
            const SizedBox(width: Spacing.xs),
            Icon(Icons.check, color: scheme.primary),
          ],
        ],
      ),
      selected: isSelected,
      onTap: onTap,
    );
  }

  String _displayName(String name) {
    final parts = name.split('-');
    if (parts.length > 2) return parts.sublist(2).join('-');
    return name;
  }

  String _qualityTag(String name) {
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

// --------------------------------------------------------
// Offline voice tile
// --------------------------------------------------------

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
