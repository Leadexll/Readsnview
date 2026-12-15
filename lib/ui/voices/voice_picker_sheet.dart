import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../services/language_names.dart';
import '../../services/settings_controller.dart';
import '../../services/tts_catalog.dart';
import '../../services/tts_catalog_service.dart';
import '../../services/tts_service.dart';
import 'voice_install_sheet.dart';

enum _VoiceFilter { all, installed, notInstalled }

Future<void> showVoicePicker(
  BuildContext context, {
  String? initialLanguageCode,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final bottomInset = MediaQuery.viewInsetsOf(sheetContext).bottom;
      final availableHeight = MediaQuery.sizeOf(sheetContext).height - bottomInset;
      return Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: availableHeight * 0.9,
            child: VoicePickerSheet(initialLanguageCode: initialLanguageCode),
          ),
        ),
      );
    },
  );
}

class VoicePickerSheet extends StatefulWidget {
  const VoicePickerSheet({super.key, this.initialLanguageCode});

  final String? initialLanguageCode;

  @override
  State<VoicePickerSheet> createState() => _VoicePickerSheetState();
}

class _VoicePickerSheetState extends State<VoicePickerSheet>
    with WidgetsBindingObserver {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  _VoiceFilter _filter = _VoiceFilter.all;
  late final String? _initialLanguageCode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final raw = widget.initialLanguageCode;
    final base = raw == null ? '' : languageSubtag(raw);
    _initialLanguageCode = base.isEmpty ? null : base;
    unawaited(_loadInitial());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshCatalog());
    }
  }

  Future<void> _loadInitial() async {
    final catalogService = context.read<TtsCatalogService>();
    await catalogService.refresh();
  }

  Future<void> _refreshCatalog() async {
    final catalogService = context.read<TtsCatalogService>();
    await catalogService.refresh();
  }

  void _onSearchChanged(String value) {
    final normalized = value.trim().toLowerCase();
    if (normalized == _query) return;
    setState(() => _query = normalized);
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  List<TtsLanguage> _filteredLanguages(TtsCatalog catalog) {
    Iterable<TtsLanguage> iterable = catalog.languages;
    switch (_filter) {
      case _VoiceFilter.all:
        break;
      case _VoiceFilter.installed:
        iterable = iterable.where((language) => language.installed);
        break;
      case _VoiceFilter.notInstalled:
        iterable = iterable.where((language) => !language.installed);
        break;
    }

    final query = _query;
    if (query.isNotEmpty) {
      iterable = iterable.where((language) {
        final names = language.names;
        final haystack = StringBuffer()
          ..write(language.code)
          ..write(' ')
          ..write(names.english)
          ..write(' ')
          ..write(names.native)
          ..write(' ')
          ..write(language.locales.map(formatLocaleTag).join(' '));
        for (final voice in language.voices) {
          haystack
            ..write(' ')
            ..write(voice.name)
            ..write(' ')
            ..write(voice.localeTag);
        }
        return haystack.toString().toLowerCase().contains(query);
      });
    }

    final list = iterable.toList();
    final initial = _initialLanguageCode;
    if (initial != null) {
      final index = list.indexWhere((language) => language.code == initial);
      if (index > 0) {
        final pinned = list.removeAt(index);
        list.insert(0, pinned);
      }
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final catalogService = context.watch<TtsCatalogService>();
    final settings = context.watch<SettingsController>();
    final catalog = catalogService.catalog;
    final filtered = _filteredLanguages(catalog);
    final initial = _initialLanguageCode;
    final initialMissing =
        initial != null && catalog.languageForCode(initial) == null;
    final showMissingCard = initialMissing &&
        _query.isEmpty &&
        _filter != _VoiceFilter.installed;
    final recents = settings.recentLanguages
        .map(catalog.languageForCode)
        .whereType<TtsLanguage>()
        .toList();
    final showRecents =
        recents.isNotEmpty && _query.isEmpty && _filter == _VoiceFilter.all;
    final showLoading =
        catalogService.isLoading && catalog.languages.isEmpty;
    final showError = catalogService.error != null &&
        catalog.languages.isEmpty &&
        !catalogService.isLoading;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
              Spacing.md, Spacing.sm, Spacing.xs, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.chooseVoiceTitle,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.download_outlined),
                tooltip: l10n.installVoiceData,
                onPressed: () => showVoiceInstallSheet(
                  context,
                  languageName: initial != null &&
                          catalog.languageForCode(initial) == null
                      ? languageNamesFor(initial).display
                      : null,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: l10n.close,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Padding(
          padding:
              const EdgeInsets.fromLTRB(Spacing.md, Spacing.xs, Spacing.md, 0),
          child: TextField(
            controller: _searchController,
            onChanged: _onSearchChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: l10n.searchLanguagesHint,
              border: const OutlineInputBorder(),
              isDense: true,
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: l10n.clearSearch,
                      onPressed: _clearSearch,
                    ),
            ),
          ),
        ),
        const SizedBox(height: Spacing.sm),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Spacing.md),
          child: Row(
            children: [
              ChoiceChip(
                label: Text(l10n.filterAll),
                selected: _filter == _VoiceFilter.all,
                onSelected: (_) =>
                    setState(() => _filter = _VoiceFilter.all),
              ),
              const SizedBox(width: Spacing.sm),
              ChoiceChip(
                label: Text(l10n.filterInstalled),
                selected: _filter == _VoiceFilter.installed,
                onSelected: (_) =>
                    setState(() => _filter = _VoiceFilter.installed),
              ),
              const SizedBox(width: Spacing.sm),
              ChoiceChip(
                label: Text(l10n.filterNotInstalled),
                selected: _filter == _VoiceFilter.notInstalled,
                onSelected: (_) =>
                    setState(() => _filter = _VoiceFilter.notInstalled),
              ),
            ],
          ),
        ),
        if (showRecents) ...[
          Padding(
            padding:
                const EdgeInsets.fromLTRB(Spacing.md, Spacing.md, Spacing.md, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                l10n.recentlyUsed,
                style: theme.textTheme.labelLarge,
              ),
            ),
          ),
          Padding(
            padding:
                const EdgeInsets.fromLTRB(Spacing.md, Spacing.xs, Spacing.md, 0),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: Spacing.sm,
                runSpacing: Spacing.xs,
                children: [
                  for (final language in recents)
                    ActionChip(
                      label: Text(language.displayName),
                      onPressed: () => _onRecentTap(language),
                    ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: Spacing.sm),
        const Divider(height: 1),
        Expanded(
          child: showLoading
              ? const Center(child: CircularProgressIndicator())
              : showError
                  ? _buildErrorState(context, catalogService)
                  : _buildLanguageList(
                      context,
                      filtered,
                      settings,
                      showMissingCard: showMissingCard,
                    ),
        ),
      ],
    );
  }

  Widget _buildLanguageList(
    BuildContext context,
    List<TtsLanguage> filtered,
    SettingsController settings, {
    required bool showMissingCard,
  }) {
    if (filtered.isEmpty && !showMissingCard) {
      return _buildEmptyState(context);
    }
    final extraBefore = showMissingCard ? 1 : 0;
    final hasCloudTile = filtered.isNotEmpty;
    final itemCount =
        extraBefore + filtered.length + (hasCloudTile ? 1 : 0);
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: Spacing.lg),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        if (showMissingCard && index == 0) {
          return _buildMissingLanguageCard(context);
        }
        final adjusted = index - extraBefore;
        if (adjusted >= filtered.length) {
          return _buildCloudTile(context);
        }
        final language = filtered[adjusted];
        return language.installed
            ? _buildInstalledLanguage(context, language, settings)
            : _buildUninstalledLanguage(context, language);
      },
    );
  }

  Widget _buildMissingLanguageCard(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final code = _initialLanguageCode;
    if (code == null) return const SizedBox.shrink();
    final names = languageNamesFor(code);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          Spacing.md, Spacing.md, Spacing.md, Spacing.xs),
      child: Card(
        color: theme.colorScheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(Spacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.record_voice_over_outlined,
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: Spacing.sm),
                  Expanded(
                    child: Text(
                      names.display,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Spacing.xs),
              Text(
                l10n.noVoiceForLanguage,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
              const SizedBox(height: Spacing.sm),
              FilledButton.tonalIcon(
                onPressed: () => _openInstallSheet(context, names.display),
                icon: const Icon(Icons.download_outlined),
                label: Text(l10n.installVoice),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInstalledLanguage(
    BuildContext context,
    TtsLanguage language,
    SettingsController settings,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final choice = settings.choiceFor(language.code);
    final autoSelected = choice == null || choice.auto;
    final localeLabels = language.locales
        .map(formatLocaleTag)
        .where((label) => label.isNotEmpty)
        .toSet()
        .take(3)
        .join(', ');
    final subtitleParts = <String>[
      l10n.voicesForLanguageCount('${language.voices.length}'),
      if (localeLabels.isNotEmpty) localeLabels,
    ];
    return ExpansionTile(
      key: ValueKey('lang-${language.code}'),
      initiallyExpanded: language.code == _initialLanguageCode,
      title: Text(language.displayName),
      subtitle: Text(
        subtitleParts.join(' • '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      childrenPadding: const EdgeInsets.only(
        left: Spacing.sm,
        right: Spacing.sm,
        bottom: Spacing.sm,
      ),
      children: [
        ListTile(
          dense: true,
          leading: const Icon(Icons.auto_awesome_outlined),
          title: Text(l10n.useAutoVoice),
          selected: autoSelected,
          trailing: autoSelected
              ? Icon(Icons.check, color: theme.colorScheme.primary)
              : null,
          onTap: () => unawaited(_applyLanguage(language: language)),
        ),
        for (final voice in language.voices)
          _buildVoiceTile(context, language, voice, choice: choice),
      ],
    );
  }

  Widget _buildVoiceTile(
    BuildContext context,
    TtsLanguage language,
    TtsVoice voice, {
    required VoiceChoice? choice,
  }) {
    final l10n = context.l10n;
    final selected =
        choice != null && !choice.auto && _matchesChoice(voice, choice);
    final subtitleParts = <String>[
      voice.localeTag,
      voice.isNetwork ? l10n.networkVoice : l10n.onDevice,
    ]..removeWhere((part) => part.isEmpty);
    return ListTile(
      dense: true,
      leading: Icon(
        voice.isNetwork
            ? Icons.cloud_outlined
            : Icons.record_voice_over_outlined,
      ),
      title: Text(
        voice.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(subtitleParts.join(' • ')),
      selected: selected,
      trailing: selected
          ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary)
          : null,
      onTap: () => unawaited(
        _applyLanguage(language: language, voice: voice),
      ),
    );
  }

  bool _matchesChoice(TtsVoice voice, VoiceChoice choice) {
    final savedName = choice.voice['name'];
    if (savedName != null && savedName.isNotEmpty) {
      return savedName == voice.name;
    }
    final savedLocale =
        normalizeLocale(choice.voice['locale'] ?? choice.locale);
    return savedLocale.isNotEmpty &&
        savedLocale == normalizeLocale(voice.locale);
  }

  Widget _buildUninstalledLanguage(
    BuildContext context,
    TtsLanguage language,
  ) {
    final l10n = context.l10n;
    final localeLabels = language.locales
        .map(formatLocaleTag)
        .where((label) => label.isNotEmpty)
        .toSet()
        .join(', ');
    return ListTile(
      title: Text(language.displayName),
      subtitle: localeLabels.isEmpty
          ? null
          : Text(
              localeLabels,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      trailing: TextButton.icon(
        onPressed: () => _openInstallSheet(context, language.displayName),
        icon: const Icon(Icons.download_outlined, size: 18),
        label: Text(l10n.install),
      ),
      onTap: () => _openInstallSheet(context, language.displayName),
    );
  }

  Widget _buildCloudTile(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      children: [
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.cloud_outlined),
          title: Text(l10n.cloudVoiceOption),
          subtitle: Text(l10n.cloudVoiceComingSoon),
          onTap: () => _showCloudComingSoon(context),
        ),
      ],
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final catalog = context.read<TtsCatalogService>().catalog;
    final String message;
    if (_query.isNotEmpty) {
      message = l10n.noLanguagesFound;
    } else if (_filter == _VoiceFilter.installed) {
      message = l10n.noInstalledVoices;
    } else if (catalog.languages.isEmpty) {
      message = l10n.noInstalledVoices;
    } else {
      message = l10n.noLanguagesToShow;
    }
    final showInstall =
        _query.isEmpty && _filter != _VoiceFilter.notInstalled;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.record_voice_over_outlined,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: Spacing.md),
            Text(
              message,
              style: theme.textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
            if (showInstall) ...[
              const SizedBox(height: Spacing.md),
              FilledButton.tonalIcon(
                onPressed: () => _openInstallSheet(context, null),
                icon: const Icon(Icons.download_outlined),
                label: Text(l10n.installVoiceData),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState(
    BuildContext context,
    TtsCatalogService catalogService,
  ) {
    final l10n = context.l10n;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48),
            const SizedBox(height: Spacing.sm),
            Text(
              l10n.voiceCatalogLoadFailed,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Spacing.md),
            FilledButton.icon(
              onPressed: () => unawaited(catalogService.refresh()),
              icon: const Icon(Icons.refresh),
              label: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openInstallSheet(
    BuildContext context,
    String? languageName,
  ) async {
    await showVoiceInstallSheet(context, languageName: languageName);
  }

  void _showCloudComingSoon(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        return AlertDialog(
          title: Text(l10n.cloudVoiceOption),
          content: Text(l10n.cloudVoiceComingSoon),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.close),
            ),
          ],
        );
      },
    );
  }

  void _onRecentTap(TtsLanguage language) {
    if (!language.installed) {
      unawaited(_openInstallSheet(context, language.displayName));
      return;
    }
    final settings = context.read<SettingsController>();
    final saved = settings.choiceFor(language.code);
    if (saved != null && !saved.auto) {
      final savedName = saved.voice['name'];
      final match =
          savedName == null ? null : language.voiceByName(savedName);
      if (match != null) {
        unawaited(_applyLanguage(language: language, voice: match));
        return;
      }
    }
    unawaited(_applyLanguage(language: language, savedChoice: saved));
  }

  Future<void> _applyLanguage({
    required TtsLanguage language,
    TtsVoice? voice,
    VoiceChoice? savedChoice,
  }) async {
    final tts = context.read<TtsService>();
    final settings = context.read<SettingsController>();
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final VoiceChoice choice;
    final String message;
    if (voice != null) {
      final voiceMap = voice.toSetVoiceMap();
      await tts.setVoice(voiceMap);
      choice = VoiceChoice(
        auto: false,
        voice: voiceMap,
        locale: voice.locale,
      );
      message = l10n.voiceSetTo(voice.name);
    } else if (savedChoice != null &&
        !savedChoice.auto &&
        savedChoice.voice.isNotEmpty) {
      await tts.setVoice(savedChoice.voice);
      choice = savedChoice;
      final savedName = savedChoice.voice['name'];
      message = l10n.voiceSetTo(
        savedName == null || savedName.isEmpty
            ? language.displayName
            : savedName,
      );
    } else {
      await tts.setLanguage(language.defaultLocale);
      choice = VoiceChoice.auto(locale: language.defaultLocale);
      message = l10n.autoVoiceSet(language.displayName);
    }
    await settings.rememberVoiceChoice(language.code, choice);
    await settings.addRecentLanguage(language.code);
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }
}
