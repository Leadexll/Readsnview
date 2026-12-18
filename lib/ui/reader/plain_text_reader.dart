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

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: blocks.length,
      itemBuilder: (context, index) {
        final block = blocks[index];
        final isHeading = block.type == ContentBlockType.heading;
        final isCurrentBlock = words.isNotEmpty &&
            currentWordIndex >= block.startWordIndex &&
            currentWordIndex <= block.endWordIndex;

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SelectableText(
            block.text,
            style: TextStyle(
              fontSize: isHeading ? 22 : 18,
              fontWeight: isHeading ? FontWeight.w700 : FontWeight.w400,
              height: 1.6,
              color: isCurrentBlock
                  ? scheme.onSurface
                  : scheme.onSurface.withValues(alpha: 0.85),
            ),
          ),
        );
      },
    );
  }
}
