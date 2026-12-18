import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../models/word_token.dart';
import '../../models/content_block.dart';

/// Flow-style reader for text documents (EPUB/DOCX/HTML/TXT/MOBI).
///
/// Renders the word list as a scrollable column of sentences, highlights the
/// sentence and word currently being read, taps a word to seek, and
/// auto-follows the dictating sentence. Unlike the PDF reader there are no
/// page rectangles, so following is done with an estimated offset that is
/// then refined with [Scrollable.ensureVisible] once the target is built.
class RichDocumentView extends StatefulWidget {
  const RichDocumentView({
    super.key,
    required this.blocks,
    required this.words,
    required this.currentWordIndex,
    required this.follow,
    required this.jumpToken,
    required this.onWordTap,
    required this.onUserScroll,
  });

  final List<ContentBlock> blocks;

  /// The tokenized words for the whole document (from [DocumentTokenizer]).
  /// Rendering and highlighting index into this list.
  final List<WordToken> words;
  final int currentWordIndex;

  /// When true the view keeps the dictating sentence on screen.
  final bool follow;

  /// Incremented by the parent to force a re-jump (the "Current" button).
  final int jumpToken;

  final ValueChanged<int> onWordTap;
  final VoidCallback onUserScroll;

  @override
  State<RichDocumentView> createState() => _RichDocumentViewState();
}

class _RichDocumentViewState extends State<RichDocumentView> {
  static const double _fontSize = 18;
  static const double _lineHeight = _fontSize * 1.5;
  static const double _sentenceGap = 12;

  final ScrollController _scroll = ScrollController();
  final Map<int, BuildContext> _sentenceContexts = {};

  final List<List<WordToken>> _sentences = [];
  final List<String> _sentenceTexts = [];
  final List<int> _sentenceStartIndices = [];

  double _viewportWidth = 360;
  int _lastFollowedSentence = -1;
  DateTime _programmaticUntil = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _rebuildSentences();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _scheduleFollow(force: true));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant RichDocumentView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.words, widget.words)) {
      _rebuildSentences();
      _lastFollowedSentence = -1;
    }

    final jumped = oldWidget.jumpToken != widget.jumpToken;
    final followResumed = !oldWidget.follow && widget.follow;
    if (jumped || followResumed) {
      _scheduleFollow(force: true);
      return;
    }
    if (widget.follow && widget.currentWordIndex != oldWidget.currentWordIndex) {
      final oldSentence = _sentencePositionFor(oldWidget.currentWordIndex);
      final newSentence = _sentencePositionFor(widget.currentWordIndex);
      if (newSentence != oldSentence) _scheduleFollow();
    }
  }

  void _rebuildSentences() {
    _sentences.clear();
    _sentenceTexts.clear();
    _sentenceStartIndices.clear();
    _sentenceContexts.clear();

    final words = widget.words;
    var i = 0;
    while (i < words.length) {
      final sentence = words[i].sentenceIndex;
      final start = i;
      while (i < words.length && words[i].sentenceIndex == sentence) {
        i++;
      }
      final group = words.sublist(start, i);
      _sentences.add(group);
      _sentenceTexts.add(group.map((w) => w.text).join(' '));
      _sentenceStartIndices.add(group.first.index);
    }
  }

  int _sentencePositionFor(int wordIndex) {
    var lo = 0;
    var hi = _sentenceStartIndices.length - 1;
    var result = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (_sentenceStartIndices[mid] <= wordIndex) {
        result = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return result;
  }

  double get _charsPerLine {
    final width = _viewportWidth - 32;
    final avgChar = _fontSize * 0.5;
    return (width / avgChar).clamp(10, 400);
  }

  double _estimateHeight(int chars) {
    final lines = (chars / _charsPerLine).ceil().clamp(1, 100000);
    return lines * _lineHeight + _sentenceGap;
  }

  double _estimateOffset(int sentencePosition) {
    var offset = 0.0;
    final limit = sentencePosition < _sentenceTexts.length
        ? sentencePosition
        : _sentenceTexts.length;
    for (var i = 0; i < limit; i++) {
      offset += _estimateHeight(_sentenceTexts[i].length);
    }
    return offset;
  }

  double get _viewportHeight =>
      _scroll.hasClients ? _scroll.position.viewportDimension : 600;

  double get _maxScrollExtent =>
      _scroll.hasClients ? _scroll.position.maxScrollExtent : 0;

  void _markProgrammatic([int milliseconds = 500]) {
    _programmaticUntil =
        DateTime.now().add(Duration(milliseconds: milliseconds));
  }

  bool get _inProgrammatic => DateTime.now().isBefore(_programmaticUntil);

  void _scheduleFollow({bool force = false}) {
    if (!widget.follow && !force) return;
    if (!_scroll.hasClients) return;
    final sentencePosition = _sentencePositionFor(widget.currentWordIndex);
    if (sentencePosition < 0) return;
    if (!force && sentencePosition == _lastFollowedSentence) return;
    _lastFollowedSentence = sentencePosition;

    _markProgrammatic(700);
    final target = (_estimateOffset(sentencePosition) -
            _viewportHeight * 0.3)
        .clamp(0.0, _maxScrollExtent);
    _scroll
        .animateTo(target,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut)
        .whenComplete(_refineVisible);
  }

  void _refineVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _sentenceContexts[_lastFollowedSentence];
      if (context == null || !context.mounted) return;
      _markProgrammatic(500);
      Scrollable.ensureVisible(
        context,
        alignment: 0.3,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (_inProgrammatic) return false;
    if (notification is ScrollStartNotification ||
        notification is ScrollUpdateNotification) {
      widget.onUserScroll();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sentenceColor = scheme.tertiary.withOpacity(0.18);
    final wordColor = scheme.primary.withOpacity(0.35);
    final currentSentence = _sentencePositionFor(widget.currentWordIndex);

    return LayoutBuilder(
      builder: (context, constraints) {
        _viewportWidth = constraints.maxWidth;
        return NotificationListener<ScrollNotification>(
          onNotification: _onScrollNotification,
          child: ListView.builder(
            controller: _scroll,
            cacheExtent: 1200,
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            itemCount: _sentences.length,
            itemBuilder: (context, index) {
              if (index == _sentencePositionFor(widget.currentWordIndex)) {
                _sentenceContexts[index] = context;
              }
              return _SentenceView(
                words: _sentences[index],
                currentWordIndex:
                    index == currentSentence ? widget.currentWordIndex : -1,
                sentenceColor: sentenceColor,
                wordColor: wordColor,
                onWordTap: widget.onWordTap,
              );
            },
          ),
        );
      },
    );
  }
}

/// A single sentence rendered as rich text with per-word tap targets.
///
/// Spans (and their gesture recognizers) are cached and only rebuilt when the
/// sentence content, the current word, or the highlight colors change, so the
/// many non-current sentences on screen stay cheap while reading.
class _SentenceView extends StatefulWidget {
  const _SentenceView({
    required this.words,
    required this.currentWordIndex,
    required this.sentenceColor,
    required this.wordColor,
    required this.onWordTap,
  });

  final List<WordToken> words;
  final int currentWordIndex;
  final Color sentenceColor;
  final Color wordColor;
  final ValueChanged<int> onWordTap;

  @override
  State<_SentenceView> createState() => _SentenceViewState();
}

class _SentenceViewState extends State<_SentenceView> {
  List<InlineSpan>? _spans;
  List<TapGestureRecognizer>? _recognizers;
  List<WordToken>? _builtWords;
  int _builtCurrentWordIndex = -2;
  Color? _builtSentenceColor;
  Color? _builtWordColor;

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    if (_recognizers == null) return;
    for (final recognizer in _recognizers!) {
      recognizer.dispose();
    }
    _recognizers = null;
  }

  /// Creates one tap recognizer per word, but only when the word list itself
  /// changes. Reusing them across highlight updates keeps playback cheap.
  void _ensureRecognizers() {
    final words = widget.words;
    if (_recognizers != null && identical(_builtWords, words)) return;
    _disposeRecognizers();
    final recognizers = <TapGestureRecognizer>[];
    for (final word in words) {
      recognizers.add(TapGestureRecognizer()
        ..onTap = () => widget.onWordTap(word.index));
    }
    _recognizers = recognizers;
    _builtWords = words;
  }

  List<InlineSpan> _buildSpans() {
    final words = widget.words;
    final current = widget.currentWordIndex;
    final sentenceIsCurrent = words.isNotEmpty &&
        current >= words.first.index &&
        current <= words.last.index;

    final recognizers = _recognizers;
    if (recognizers == null) {
      return [const TextSpan(text: '')];
    }
    final spans = <InlineSpan>[];
    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      final isCurrentWord = word.index == current;
      spans.add(TextSpan(
        text: word.text,
        recognizer: recognizers[i],
        style: TextStyle(
          backgroundColor: isCurrentWord
              ? widget.wordColor
              : (sentenceIsCurrent ? widget.sentenceColor : null),
        ),
      ));
      if (i != words.length - 1) {
        spans.add(const TextSpan(text: ' '));
      }
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    _ensureRecognizers();

    final needsRebuild = _spans == null ||
        !identical(_builtWords, widget.words) ||
        _builtCurrentWordIndex != widget.currentWordIndex ||
        _builtSentenceColor != widget.sentenceColor ||
        _builtWordColor != widget.wordColor;
    if (needsRebuild) {
      _spans = _buildSpans();
      _builtWords = widget.words;
      _builtCurrentWordIndex = widget.currentWordIndex;
      _builtSentenceColor = widget.sentenceColor;
      _builtWordColor = widget.wordColor;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Text.rich(
          TextSpan(children: _spans ?? const <InlineSpan>[]),
          style: Theme.of(context)
              .textTheme
              .bodyLarge
              ?.copyWith(fontSize: 18, height: 1.5),
        ),
      ),
    );
  }
}