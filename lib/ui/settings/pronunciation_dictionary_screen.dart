import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../services/settings_controller.dart';

/// Settings screen for managing the pronunciation dictionary
/// (word -> replacement spelling, applied before TTS synthesis).
class PronunciationDictionaryScreen extends StatefulWidget {
  const PronunciationDictionaryScreen({super.key});

  @override
  State<PronunciationDictionaryScreen> createState() =>
      _PronunciationDictionaryScreenState();
}

class _PronunciationDictionaryScreenState
    extends State<PronunciationDictionaryScreen> {
  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final l10n = context.l10n;
    final entries = settings.pronunciations;
    final sorted = entries.keys.toList()..sort();

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.pronunciationDictionaryTitle),
        actions: [
          if (sorted.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_sweep_outlined),
              tooltip: l10n.clearPronunciation,
              onPressed: () => _confirmClear(context, settings),
            ),
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: l10n.addPronunciation,
            onPressed: () => _editEntry(context, settings),
          ),
        ],
      ),
      body: sorted.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(Spacing.lg),
                child: Text(
                  l10n.pronunciationEmpty,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
            )
          : ListView.builder(
              itemCount: sorted.length,
              itemBuilder: (context, index) {
                final word = sorted[index];
                final replacement = entries[word]!;
                return ListTile(
                  leading: const Icon(Icons.translate),
                  title: Text(word),
                  subtitle: Text(replacement),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _editEntry(context, settings, word: word),
                );
              },
            ),
    );
  }

  Future<void> _confirmClear(
    BuildContext context,
    SettingsController settings,
  ) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.clearPronunciation),
        content: Text(l10n.pronunciationClearConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.clearPronunciation),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await settings.clearPronunciations();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.pronunciationRemoved)),
        );
      }
    }
  }

  Future<void> _editEntry(
    BuildContext context,
    SettingsController settings, {
    String? word,
  }) async {
    final l10n = context.l10n;
    final wordController =
        TextEditingController(text: word ?? '');
    final replacementController = TextEditingController(
      text: word != null ? settings.pronunciations[word] ?? '' : '',
    );

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) {
        final existing = word;
        return AlertDialog(
          title: Text(existing == null
              ? l10n.addPronunciation
              : l10n.editPronunciation),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: wordController,
                autofocus: existing == null,
                decoration: InputDecoration(
                  labelText: l10n.pronunciationWordLabel,
                  hintText: l10n.pronunciationWordHint,
                ),
              ),
              const SizedBox(height: Spacing.md),
              TextField(
                controller: replacementController,
                autofocus: existing != null,
                decoration: InputDecoration(
                  labelText: l10n.pronunciationReplacementLabel,
                  hintText: l10n.pronunciationReplacementHint,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.save),
            ),
          ],
        );
      },
    );

    if (saved == true) {
      final w = wordController.text.trim();
      final r = replacementController.text.trim();
      wordController.dispose();
      replacementController.dispose();
      if (!context.mounted) return;
      if (w.isEmpty || r.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.pronunciationInvalid)),
        );
        return;
      }
      if (word != null && w != word) {
        // The word itself changed: remove the old key first.
        await settings.removePronunciation(word);
      }
      await settings.addPronunciation(w, r);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.pronunciationSaved)),
        );
      }
    }
  }
}
