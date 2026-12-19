import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../models/content_block.dart';
import '../../models/word_token.dart';

class PlainTextReader extends StatefulWidget {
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
  State<PlainTextReader> createState() => _PlainTextReaderState();
}

class _PlainTextReaderState extends State<PlainTextReader> {
  /// Tap recognizers per word index, created on demand for visible blocks
  /// and disposed when the word list changes or the widget is disposed.
  final Map<int, TapGestureRecognizer> _recognizers = {};
  List<WordToken>? _builtWords;

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  TapGestureRecognizer _recognizerFor(WordToken word) {
    return _recognizers.putIfAbsent(
      word.index,
      () => TapGestureRecognizer()
        ..onTap = () => widget.onWordTap(word.index),
    );
  }

  @override
  Widget build(BuildContext context) {
    final blocks = widget.blocks;
    final words = widget.words;
    final currentWordIndex = widget.currentWordIndex;
    if (!identical(_builtWords, words)) {
      _disposeRecognizers();
      _builtWords = words;
    }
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

          final fontSize = isHeading ? 22.0 : 18.0;
          final fontWeight =
              isHeading ? FontWeight.w700 : FontWeight.w400;
          final baseStyle = TextStyle(
            fontSize: fontSize,
            fontWeight: fontWeight,
            height: 1.6,
            color: isCurrentSentence
                ? scheme.onSurface
                : scheme.onSurface.withValues(alpha: 0.85),
          );

          // Per-word highlight spans (same colors as the rich view) with
          // per-word tap recognizers so tapping seeks to that word. Falls
          // back to plain block text when the block cannot be mapped to a
          // token range (e.g. words not loaded yet).
          final (start, count) = _blockWordRange(block);
          final end = start + count > words.length
              ? words.length
              : start + count;
          final slice = start >= 0 && count > 0 && start < words.length
              ? words.sublist(start, end)
              : const <WordToken>[];

          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GestureDetector(
              onLongPress: () => _onBlockLongPress(block),
              child: slice.isEmpty
                  ? SelectableText(
                      block.text,
                      style: baseStyle,
                      onTap: () => _onBlockTap(block),
                    )
                  : SelectableText.rich(
                      TextSpan(
                        style: baseStyle,
                        children: [
                          for (var i = 0; i < slice.length; i++) ...[
                            TextSpan(
                              text: slice[i].text,
                              recognizer: _recognizerFor(slice[i]),
                              style: TextStyle(
                                backgroundColor:
                                    slice[i].index == currentWordIndex
                                        ? scheme.primary.withValues(alpha: 0.35)
                                        : (currentSentence != null &&
                                                slice[i].sentenceIndex ==
                                                    currentSentence)
                                            ? scheme.tertiary
                                                .withValues(alpha: 0.18)
                                            : null,
                              ),
                            ),
                            if (i != slice.length - 1)
                              const TextSpan(text: ' '),
                          ],
                        ],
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
    if (startIndex >= 0) widget.onWordTap(startIndex);
  }

  void _onBlockLongPress(TextBlock block) {
    final longPress = widget.onWordLongPress;
    if (longPress == null) return;
    final startIndex = _blockFirstWordIndex(block);
    if (startIndex >= 0) longPress(startIndex);
  }

  static final RegExp _wordRegex = RegExp(r'\S+');

  /// Range of [words] belonging to [block]: (startIndex, wordCount), or
  /// (-1, 0) when unmappable. Mirrors DocumentTokenizer order: TextBlocks
  /// only, words counted by \S+ matches in block order.
  (int, int) _blockWordRange(TextBlock block) {
    var start = 0;
    for (final b in widget.blocks) {
      if (identical(b, block)) {
        return (start, _wordRegex.allMatches(block.text).length);
      }
      if (b is TextBlock) {
        start += _wordRegex.allMatches(b.text).length;
      }
    }
    return (-1, 0);
  }

  /// Maps a [block] to the index of its first word in [words] by summing the
  /// word counts of every block before it. Returns -1 when unmappable.
  int _blockFirstWordIndex(TextBlock block) {
    var start = 0;
    for (final b in widget.blocks) {
      if (identical(b, block)) return start;
      if (b is TextBlock) {
        start += _wordRegex.allMatches(b.text).length;
      }
    }
    return -1;
  }
}
