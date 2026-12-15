import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../data/book_repository.dart';
import '../../models/book.dart';
import '../../models/word_token.dart';
import '../../services/pdf_word_service.dart';
import '../../services/tts_service.dart';
import 'reader_controller.dart';
import 'reader_controls.dart';

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.book});
  final Book book;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  final PdfViewerController _pdfController = PdfViewerController();
  late final ReaderController _reader;
  bool _showControls = true;
  bool _loadingText = true;
  String? _textError;
  bool _noTextLayer = false;
  int? _shownPage;

  @override
  void initState() {
    super.initState();
    _reader = ReaderController(book: widget.book);
    _reader.addListener(_onReaderChanged);
  }

  @override
  void dispose() {
    _reader.removeListener(_onReaderChanged);
    _reader.dispose();
    super.dispose();
  }

  void _onReaderChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _onDocumentLoaded(PdfDocument document) async {
    _reader.setDocument(document);
    setState(() {
      _loadingText = true;
      _textError = null;
      _noTextLayer = false;
    });
    try {
      await _extractAllWords(document);
      if (!mounted) return;
      // Restore last position.
      final start =
          widget.book.lastWordIndex.clamp(0, _reader.words.length - 1);
      _reader.setCurrentWordIndex(start, notify: true);
      // Wire TTS.
      final tts = context.read<TtsService>();
      tts.load(
        words: _reader.words,
        startWordIndex: start,
        bookTitle: widget.book.title,
      );
      tts.onWordChanged = (index) {
        _reader.setCurrentWordIndex(index, notify: true);
        _saveProgress(index);
        _scrollToCurrentWord();
      };
      tts.onFinished = () {
        _saveProgress(_reader.currentWordIndex);
      };
      if (_reader.words.isEmpty) {
        setState(() {
          _noTextLayer = true;
          _loadingText = false;
        });
      } else {
        setState(() {
          _loadingText = false;
        });
        // Jump to last position.
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _scrollToCurrentWord());
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingText = false;
        _textError = 'Could not read text from this PDF: $e';
      });
    }
  }

  Future<void> _extractAllWords(PdfDocument document) async {
    final all = <WordToken>[];
    final byPage = <int, List<WordToken>>{};
    var sentenceIndex = 0;
    var globalIndex = 0;
    for (var pageNum = 1; pageNum <= document.pages.length; pageNum++) {
      final pageWords = await PdfWordService.extractPage(
        document: document,
        pageNumber: pageNum,
        startIndex: globalIndex,
        startSentenceIndex: sentenceIndex,
      );
      byPage[pageNum] = pageWords.words;
      all.addAll(pageWords.words);
      if (pageWords.words.isNotEmpty) {
        globalIndex = pageWords.words.last.index + 1;
        sentenceIndex = pageWords.words.last.sentenceIndex + 1;
      }
      // Yield to UI every few pages.
      if (pageNum % 3 == 0) {
        await Future<void>.delayed(Duration.zero);
      }
    }
    _reader.setWords(all, byPage);
    // Persist total words.
    if (mounted) {
      context.read<BookRepository>().updateProgress(
            widget.book.id,
            lastWordIndex: widget.book.lastWordIndex,
            totalWords: all.length,
          );
    }
  }

  void _saveProgress(int index) {
    context.read<BookRepository>().updateProgress(
          widget.book.id,
          lastWordIndex: index,
          totalWords: _reader.words.length,
        );
  }

  void _scrollToCurrentWord() {
    final word = _reader.currentWord;
    if (word == null) return;
    if (!_pdfController.isReady) return;
    // Keep the page still: only switch to another page, never pan or zoom
    // within a page. Panning/zooming is disabled on the viewer.
    if (_shownPage == word.pageNumber) return;
    try {
      _pdfController.goToPage(
        pageNumber: word.pageNumber,
        duration: Duration.zero,
      );
      _shownPage = word.pageNumber;
    } catch (_) {
      // Best-effort; page may not be laid out yet.
    }
  }

  void _handleTap(Offset localPosition) {
    // Tap center toggles controls; tap on a word jumps to it.
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final size = box.size;
    final inCenter = localPosition.dx > size.width * 0.25 &&
        localPosition.dx < size.width * 0.75 &&
        localPosition.dy > size.height * 0.25 &&
        localPosition.dy < size.height * 0.75;
    // Try word hit first.
    final word = _hitTestWord(localPosition);
    if (word != null) {
      final tts = context.read<TtsService>();
      tts.jumpToWord(word.index);
      _reader.setCurrentWordIndex(word.index, notify: true);
      _saveProgress(word.index);
      setState(() => _showControls = true);
      return;
    }
    if (inCenter) {
      setState(() => _showControls = !_showControls);
    }
  }

  WordToken? _hitTestWord(Offset localPosition) {
    if (!_pdfController.isReady) return null;
    try {
      final pos = _pdfController.getPdfPageHitTestResult(
        localPosition,
        useDocumentLayoutCoordinates: false,
      );
      if (pos == null) return null;
      final pageNumber = pos.page.pageNumber;
      // pos.offset is a PdfPoint in PDF page coordinates (bottom-left origin).
      final pageOffset = Offset(pos.offset.x, pos.offset.y);
      final words = _reader.wordsByPage[pageNumber];
      if (words == null) return null;
      for (final w in words) {
        if (_rectContains(w.bounds, pageOffset)) {
          return w;
        }
      }
    } catch (_) {
      // Hit-testing is best-effort; ignore and fall back to center-toggle.
    }
    return null;
  }

  bool _rectContains(Rect bounds, Offset point) {
    final inflated = bounds.inflate(2);
    return point.dx >= inflated.left &&
        point.dx <= inflated.right &&
        point.dy >= inflated.top &&
        point.dy <= inflated.bottom;
  }

  @override
  Widget build(BuildContext context) {
    final tts = context.watch<TtsService>();
    final themeMode = context.watch<ThemeController>().mode;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: _showControls
          ? AppBar(
              title: Text(widget.book.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                if (_reader.currentWord != null)
                  IconButton(
                    icon: const Icon(Icons.my_location),
                    tooltip: 'Jump to current word',
                    onPressed: _scrollToCurrentWord,
                  ),
              ],
            )
          : null,
      body: Stack(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTapUp: (d) => _handleTap(d.localPosition),
            child: PdfViewer.file(
              widget.book.path,
              controller: _pdfController,
              params: PdfViewerParams(
                backgroundColor: _readerBackground(themeMode),
                // Keep the PDF stationary: no dragging, no pinch-zoom.
                panEnabled: false,
                scaleEnabled: false,
                // Show the whole page and keep it that way (fit page), so the
                // document is fully visible without panning.
                sizeDelegateProvider: PdfViewerSizeDelegateProviderLegacy(
                  calculateInitialZoom:
                      (document, controller, fitZoom, coverZoom) => fitZoom,
                ),
                onViewerReady: (document, controller) async {
                  await _onDocumentLoaded(document);
                },
                pageOverlaysBuilder: (context, pageRect, page) {
                  return [_buildHighlightOverlay(context, pageRect, page)];
                },
                onPageChanged: (pageNumber) {
                  _reader.setCurrentPage(pageNumber ?? 1);
                },
              ),
            ),
          ),
          if (_loadingText)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(),
            ),
          if (_noTextLayer) _buildNoTextLayerBanner(context),
          if (_textError != null) _buildErrorBanner(context, _textError!),
        ],
      ),
      bottomNavigationBar: _showControls
          ? ReaderControls(
              tts: tts,
              hasWords: _reader.words.isNotEmpty,
              onPlayPause: () => _onPlayPause(tts),
              onStop: () => tts.stop(),
              onNext: () => tts.nextSentence(),
              onPrevious: () => tts.previousSentence(),
              onSpeedChanged: (v) => tts.setSpeed(v),
              onVoicePick: () => _pickVoice(context, tts),
            )
          : null,
    );
  }

  Color _readerBackground(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.light:
        return const Color(0xFFF2F2F2);
      case AppThemeMode.dark:
        return const Color(0xFF1A1A1A);
      case AppThemeMode.sepia:
        return const Color(0xFFF4ECD8);
      case AppThemeMode.trueBlack:
        return const Color(0xFF000000);
    }
  }

  Widget _buildHighlightOverlay(
      BuildContext context, Rect pageRect, PdfPage page) {
    final pageNumber = page.pageNumber;
    final words = _reader.wordsByPage[pageNumber];
    if (words == null || words.isEmpty) return const SizedBox.shrink();
    final current = _reader.currentWord;
    final currentSentence = current?.sentenceIndex;

    // Build list of rects to paint.
    final sentenceRects = <Rect>[];
    Rect? wordRect;
    if (currentSentence != null) {
      for (final w in words) {
        if (w.sentenceIndex == currentSentence) {
          final r = _pdfRectToPageRect(w.bounds, page, pageRect);
          sentenceRects.add(r);
          if (current != null && w.index == current.index) {
            wordRect = r;
          }
        }
      }
    }

    if (sentenceRects.isEmpty && wordRect == null) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: CustomPaint(
        size: pageRect.size,
        painter: _HighlightPainter(
          sentenceRects: sentenceRects,
          wordRect: wordRect,
          sentenceColor:
              Theme.of(context).colorScheme.tertiary.withOpacity(0.18),
          wordColor: Theme.of(context).colorScheme.primary.withOpacity(0.35),
        ),
      ),
    );
  }

  Rect _pdfRectToPageRect(Rect pdfRect, PdfPage page, Rect pageRect) {
    // pdfRect stores raw PDF coords (origin bottom-left, PDF points) as:
    // left=pdfLeft, top(pdfRect.top)=pdfBottom, right=pdfRight, bottom(pdfRect.bottom)=pdfTop.
    final pageHeight = page.height;
    final pageWidth = page.width;
    final sx = pageRect.width / pageWidth;
    final sy = pageRect.height / pageHeight;
    // Convert PDF bottom-left origin to widget top-left origin.
    final left = pdfRect.left * sx;
    final top = (pageHeight - pdfRect.bottom) * sy; // pageHeight - pdfTop
    final right = pdfRect.right * sx;
    final bottom = (pageHeight - pdfRect.top) * sy; // pageHeight - pdfBottom
    return Rect.fromLTRB(left, top, right, bottom);
  }

  Widget _buildNoTextLayerBanner(BuildContext context) {
    return Positioned(
      left: Spacing.md,
      right: Spacing.md,
      top: Spacing.md,
      child: Material(
        elevation: 2,
        borderRadius: BorderRadius.circular(12),
        color: Theme.of(context).colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(Spacing.md),
          child: Row(
            children: [
              Icon(Icons.info_outline,
                  color: Theme.of(context).colorScheme.onErrorContainer),
              const SizedBox(width: Spacing.sm),
              Expanded(
                child: Text(
                  'This PDF has no selectable text layer (it may be scanned). OCR comes in stage 3.',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorBanner(BuildContext context, String message) {
    return Positioned(
      left: Spacing.md,
      right: Spacing.md,
      top: Spacing.md,
      child: Material(
        elevation: 2,
        borderRadius: BorderRadius.circular(12),
        color: Theme.of(context).colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(Spacing.md),
          child: Text(message,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer)),
        ),
      ),
    );
  }

  Future<void> _onPlayPause(TtsService tts) async {
    if (_reader.words.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No readable text found in this document.')),
      );
      return;
    }
    if (tts.state == TtsState.playing) {
      await tts.pause();
    } else {
      // Ensure tts is loaded with current words/position.
      tts.load(
        words: _reader.words,
        startWordIndex: _reader.currentWordIndex,
        bookTitle: widget.book.title,
      );
      tts.onWordChanged = (index) {
        _reader.setCurrentWordIndex(index, notify: true);
        _saveProgress(index);
        _scrollToCurrentWord();
      };
      tts.onFinished = () => _saveProgress(_reader.currentWordIndex);
      await tts.play();
    }
  }

  Future<void> _pickVoice(BuildContext context, TtsService tts) async {
    final voices = await tts.getVoices();
    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          builder: (context, scrollController) {
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(Spacing.md),
                  child: Text('Choose a voice',
                      style: Theme.of(context).textTheme.titleLarge),
                ),
                Expanded(
                  child: voices.isEmpty
                      ? const Center(
                          child: Text('No voices reported by the system.'))
                      : ListView.builder(
                          controller: scrollController,
                          itemCount: voices.length,
                          itemBuilder: (context, index) {
                            final v = Map<String, String>.from(
                                (voices[index] as Map)
                                    .map((k, val) => MapEntry('$k', '$val')));
                            final name = v['name'] ?? 'Voice ${index + 1}';
                            final locale = v['locale'] ?? '';
                            return ListTile(
                              title: Text(name),
                              subtitle: Text(locale),
                              onTap: () {
                                tts.setVoice(v);
                                Navigator.pop(context);
                              },
                            );
                          },
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _HighlightPainter extends CustomPainter {
  _HighlightPainter({
    required this.sentenceRects,
    required this.wordRect,
    required this.sentenceColor,
    required this.wordColor,
  });

  final List<Rect> sentenceRects;
  final Rect? wordRect;
  final Color sentenceColor;
  final Color wordColor;

  @override
  void paint(Canvas canvas, Size size) {
    final sentencePaint = Paint()..color = sentenceColor;
    for (final r in sentenceRects) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(r.inflate(1), const Radius.circular(2)),
        sentencePaint,
      );
    }
    if (wordRect != null) {
      final wordPaint = Paint()..color = wordColor;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            wordRect!.inflate(1.5), const Radius.circular(3)),
        wordPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HighlightPainter oldDelegate) {
    return oldDelegate.wordRect != wordRect ||
        oldDelegate.sentenceRects.length != sentenceRects.length ||
        oldDelegate.wordColor != wordColor;
  }
}
