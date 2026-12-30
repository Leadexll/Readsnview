import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/debug_log.dart';
import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../services/neural_voice_manifest.dart';
import '../../services/neural_voice_store.dart';
import '../../services/tts_service.dart';

class ManageVoiceDownloadsScreen extends StatelessWidget {
  const ManageVoiceDownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<NeuralVoiceStore>();
    final scheme = Theme.of(context).colorScheme;
    final downloaded = neuralVoiceManifest
        .where((spec) => store.statusOf(spec.id).isDownloaded)
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Manage voice downloads')),
      body: downloaded.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(Spacing.lg),
                child: Text(
                  'No offline voices are downloaded.',
                  style: Theme.of(context)
                      .textTheme
                      .bodyLarge
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            )
          : ListView(
              children: [
                for (final spec in downloaded)
                  ListTile(
                    leading: const Icon(Icons.record_voice_over_outlined),
                    title: Text(_labelFor(context, spec)),
                    subtitle: Text(neuralVoiceSizeLabel(spec.size)),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Delete',
                      onPressed: () => unawaited(_confirmDelete(context, spec)),
                    ),
                  ),
              ],
            ),
    );
  }

  String _labelFor(BuildContext context, NeuralVoiceSpec spec) {
    final l10n = context.l10n;
    switch (spec.labelKey) {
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
        return spec.id;
    }
  }

  Future<void> _confirmDelete(
      BuildContext context, NeuralVoiceSpec spec) async {
    final store = context.read<NeuralVoiceStore>();
    final tts = context.read<TtsService>();
    final label = _labelFor(context, spec);
    final messenger = ScaffoldMessenger.of(context);

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete voice?'),
        content: Text(
            '$label (${neuralVoiceSizeLabel(spec.size)}) will be removed from '
            'this phone. You can download it again later.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await tts.stop();
      await store.delete(spec);
      await tts.resetNeural();
      messenger.showSnackBar(SnackBar(content: Text('$label deleted')));
    } catch (e, st) {
      await log.error('delete voice ${spec.id} failed: $e', st);
      messenger.showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }
}
