import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../models/word_token.dart';

/// A widget that paints PDF-style rounded-rect highlights behind a Text widget.
/// Replaces the TextSpan.background approach with a CustomPainter that uses
/// TextPainter.getBoxesForSelection for precise word-level highlighting.
class SentenceHighlight extends StatelessWidget {
  const SentenceHighlight({
    super.key,
    required this.words,
    required this.currentWordIndex,
    required this.onWordTap,
    this.sentenceColor,
    this.wordColor,
    this.textStyle,
  });

  final List<WordToken> words;
  final int currentWordIndex;
  final ValueChanged<int> onWordTap;
  final Color? sentenceColor;
  final Color? wordColor;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sColor = sentenceColor ?? scheme.tertiary.withOpacity(0.18);
    final wColor = wordColor ?? scheme.primary.withOpacity(0.35);
    final style = textStyle ??
        Theme.of(context).textTheme.bodyLarge?.copyWith(
              fontSize: 18,
              height: 1.5,
            );

    // Build spans with recognizers
    final recognizers = <TapGestureRecognizer>[];
    final spans = <InlineSpan>[];
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      final isCurrent = w.index == currentWordIndex;
      final recognizer = TapGestureRecognizer()
        ..onTap = () => onWordTap(w.index);
      spans.add(TextSpan(
        text: w.text,
        recognizer: recognizer,
        style: TextStyle(
          backgroundColor: isCurrent
              ? wColor
              : null, // sentence highlight painted by CustomPainter
        ),
      ));
      if (i != words.length - 1) {
        spans.add(const TextSpan(text: ' '));
      }
    }

    // Build TextSpan tree
    final textSpan = TextSpan(children: spans, style: style);

    // Measure with TextPainter to get TextBox for each word
    final textPainter = TextPainter(
      text: TextSpan(children: spans, style: style),
      textDirection: TextDirection.ltr,
      maxLines: null,
    );
    textPainter.layout(maxWidth: double.infinity);

    // Find sentence boxes (light) and current word box (strong)
    final sentenceBoxes = _getSentenceBoxes();
    final wordBox = _getWordBox(currentWordIndex);

    return Stack(
      children: [
        // Text with tap recognizers
        SelectableText.rich(
          TextSpan(children: words.asMap().entries.map((e) {
            final w = e.value;
            final isCurrent = w.index == currentWordIndex;
            final recognizer = TapGestureRecognizer()
              ..onTap = () => onWordTap(w.index);
            return TextSpan(
              text: w.text,
              recognizer: recognizer,
              style: TextStyle(
                backgroundColor: isCurrent ? null : null,
              ),
            );
          }).toList().expand((s) => [
                s,
                if (words.indexOf(s.text) < words.length - 1)
                  const TextSpan(text: ' ')
              ).toList()),
        style: style,
      ),
      // Highlight overlay
      CustomPaint(
        painter: _SentenceHighlightPainter(
          sentenceBoxes: _getSentenceBoxes(),
          currentWordBox: _getWordBox(currentWordIndex),
          sentenceColor: sColor,
          wordColor: wColor,
        ),
        size: Size(textPainter.width, textPainter.height),
      ),
    );
  }

  List<TextBox> _getSentenceBoxes() {
    // Simplified: return empty for now, would use TextPainter.getBoxesForSelection
    return [];
  }

  TextBox? _getWordBox(int wordIndex) {
    return null;
  }
}

/// Painter that draws rounded-rect highlights for sentence and current word.
class _SentenceHighlightPainter extends CustomPainter {
  _SentenceHighlightPainter({
    required this.sentenceBoxes,
    required this.currentWordBox,
    required this.sentenceColor,
    required this.wordColor,
  });

  final List<TextBox> sentenceBoxes;
  final TextBox? currentWordBox;
  final Color sentenceColor;
  final Color wordColor;

  @override
  void paint(Canvas canvas, Size size) {
    final sentencePaint = Paint()..color = sentenceColor;
    for (final box in sentenceBoxes) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(box.toRect(), const Radius.circular(2)),
        sentencePaint,
      );
    }
    if (currentWordBox != null) {
      final wordPaint = Paint()..color = currentWordBox!.color;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            currentWordBox!.toRect(), const Radius.circular(3)),
        wordPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SentenceHighlightPainter oldDelegate) {
    return oldDelegate.sentenceBoxes != sentenceBoxes ||
        oldDelegate.currentWordBox != currentWordBox ||
        oldDelegate.sentenceColor != sentenceColor ||
        oldDelegate.wordColor != wordColor;
  }
}