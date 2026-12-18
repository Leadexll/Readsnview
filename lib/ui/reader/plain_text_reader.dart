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
    this.onWordLongPress,
  });

  final List<ContentBlock> blocks;
  final List<WordToken> words;
  final int currentWordIndex;
  final String title;
  final ValueChanged<int> onWordTap;
  final ValueChanged<int>? onWordLongPress;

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
            child: GestureDetector(
              onLongPress: () => _onBlockLongPress(block),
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
                onTap: () => _onBlockTap(block),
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

  void _onBlockTap(TextBlock block) {
    final startIndex = _blockFirstWordIndex(block);
    if (startIndex >= 0) onWordTap(startIndex);
  }

  void _onBlockLongPress(TextBlock block) {
    final longPress = onWordLongPress;
    if (longPress == null) return;
    final startIndex = _blockFirstWordIndex(block);
    if (startIndex >= 0) longPress(startIndex);
  }

  static final RegExp _wordRegex = RegExp(r'\S+');

  /// Maps a [block] to the index of its first word in [words] by summing the
  /// word counts of every block before it. Returns -1 when unmappable.
  int _blockFirstWordIndex(TextBlock block) {
    var start = 0;
    for (final b in blocks) {
      if (identical(b, block)) return start;
      if (b is TextBlock) {
        start += _wordRegex.allMatches(b.text).length;
      }
    }
    return -1;
  }
}
