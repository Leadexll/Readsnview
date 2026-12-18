import 'package:flutter/material.dart';

import '../../models/content_block.dart';
import '../../models/word_token.dart';

class PlainTextReader extends StatelessWidget {
  const PlainTextReader({
    super.key,
    required this.blocks,
    required this.words,
    required this.currentWordIndex,
    required this.title,
    required this.onWordTap,
  });

  final List<ContentBlock> blocks;
  final List<WordToken> words;
  final int currentWordIndex;
  final String title;
  final ValueChanged<int> onWordTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final currentWord = currentWordIndex >= 0 && currentWordIndex < words.length
        ? words[currentWordIndex]
        : null;
    final currentSentence = currentWord?.sentenceIndex;

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: blocks.length,
      itemBuilder: (context, index) {
        final block = blocks[index];

        if (block is TextBlock) {
          final isCurrentSentence = currentSentence != null &&
              block.sentenceIndex == currentSentence;
          final isHeading = block.style != null &&
              (block.style!.fontWeight == FontWeight.w700 ||
                  block.style!.fontWeight == FontWeight.bold);

          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SelectableText(
              block.text,
              style: TextStyle(
                fontSize: isHeading ? 22 : 18,
                fontWeight: isHeading ? FontWeight.w700 : FontWeight.w400,
                height: 1.6,
                color: isCurrentSentence
                    ? scheme.onSurface
                    : scheme.onSurface.withValues(alpha: 0.85),
              ),
            ),
          );
        }

        if (block is ImageBlock) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Center(
              child: block.altText != null
                  ? Text(block.altText!,
                      style: TextStyle(color: scheme.onSurfaceVariant))
                  : Image.memory(block.bytes),
            ),
          );
        }

        return const SizedBox.shrink();
      },
    );
  }
}
