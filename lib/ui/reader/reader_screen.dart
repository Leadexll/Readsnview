import 'dart:async';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../data/book_repository.dart';
import '../../models/book.dart';
import '../../models/word_token.dart';
import '../../services/language_detector.dart';
import '../../services/pdf_word_service.dart';
import '../../services/settings_controller.dart';
import '../../services/tts_catalog.dart';
import '../../services/tts_catalog_service.dart';
import '../../services/tts_service.dart';
import '../voices/voice_install_sheet.dart';
import '../voices/voice_picker_sheet.dart';
import 'reader_controller.dart';
import 'reader_controls.dart';

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.book});
  final Book book;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen>
    with WidgetsBindingObserver {
  final PdfViewerController _pdfController = PdfViewerController();
  late final ReaderController _reader;
  bool _showControls = true;
  bool _loadingText = true;
  String? _textError;
  bool _noTextLayer = false;
  int? _shownPage;
  DetectedLanguage? _detectedLanguage;
  bool _voiceStateReady = false;
  String? _appliedVoiceKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reader = ReaderController(book: widget.book);
    _reader.addListener(_onReaderChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reader.removeListener(_onReaderChanged);
    _reader.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _reader.words.isNotEmpty) {
      unawaited(_detectAndApplyVoice(refresh: true));
    }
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
        unawaited(_detectAndApplyVoice(refresh: true));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingText = false;
        _textError = '$e';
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

  String _languageSample(List<WordToken> words) {
    const limit = 1500;
    final count = words.length;
    final indices = <int>{};
    if (count <= limit) {
      for (var i = 0; i < count; i++) {
        indices.add(i);
      }
    } else {
      for (var i = 0; i < limit; i++) {
        indices.add((i * (count - 1) / (limit - 1)).round());
      }
    }
    return indices.map((index) => words[index].text).join(' ');
  }

  String _voiceSignature(TtsLanguage language, VoiceChoice? choice) {
    if (choice != null && choice.auto) {
      return 'auto:${language.code}:${language.defaultLocale}';
    }
    if (choice != null && !choice.auto) {
      final name = choice.voice['name'] ?? '';
      final locale = choice.voice['locale'] ?? choice.locale;
      return 'voice:${language.code}:$locale:$name';
    }
    final preferred = language.preferredVoice;
    if (preferred != null) {
      return 'preferred:${language.code}:${preferred.locale}:${preferred.name}';
    }
    return 'preferred:${language.code}:${language.defaultLocale}';
  }

  Future<void> _detectAndApplyVoice({bool refresh = false}) async {
    final words = _reader.words;
    if (words.isEmpty) return;
    final detected = LanguageDetector.detect(_languageSample(words));
    if (!mounted) return;

    final catalogService = context.read<TtsCatalogService>();
    final tts = context.read<TtsService>();
    final settings = context.read<SettingsController>();

    if (detected?.code != _detectedLanguage?.code) {
      _detectedLanguage = detected;
      _appliedVoiceKey = null;
      _voiceStateReady = false;
    }

    if (refresh) {
      await catalogService.refresh();
    } else {
      await catalogService.ensureCatalog();
    }
    if (!mounted) return;
    if (catalogService.error != null &&
        catalogService.catalog.languages.isEmpty) {
      setState(() => _voiceStateReady = false);
      return;
    }

    final code = detected?.code;
    if (code != null) {
      final language = catalogService.catalog.languageForCode(code);
      if (language != null && language.installed) {
        final choice = settings.choiceFor(code);
        final signature = _voiceSignature(language, choice);
        if (_appliedVoiceKey != signature) {
          if (choice != null && !choice.auto && choice.voice.isNotEmpty) {
            await tts.setVoice(choice.voice);
          } else if (choice != null && choice.auto) {
            await tts.setLanguage(language.defaultLocale);
          } else {
            final preferred = language.preferredVoice;
            if (preferred != null) {
              await tts.setVoice(preferred.toSetVoiceMap());
            } else {
              await tts.setLanguage(language.defaultLocale);
            }
          }
          if (!mounted) return;
          _appliedVoiceKey = signature;
          await settings.addRecentLanguage(code);
        }
      } else {
        _appliedVoiceKey = null;
      }
    } else {
      _appliedVoiceKey = null;
    }

    if (!mounted) return;
    setState(() => _voiceStateReady = true);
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
    final l10n = context.l10n;
    final settings = context.watch<SettingsController>();
    final catalogService = context.watch<TtsCatalogService>();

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
                    tooltip: l10n.jumpToCurrentWord,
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
          _buildTopBanners(context, settings, catalogService.catalog),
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
              onVoicePick: () => _pickVoice(context),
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

  Widget _buildTopBanners(
    BuildContext context,
    SettingsController settings,
    TtsCatalog catalog,
  ) {
    final banners = <Widget>[];
    if (_noTextLayer) {
      banners.add(
        _buildMessageBanner(
          context,
          context.l10n.noTextLayerBanner,
          icon: Icons.info_outline,
        ),
      );
    }
    if (_textError != null) {
      banners.add(
        _buildMessageBanner(
          context,
          context.l10n.errorReadingPdf(_textError!),
          icon: Icons.error_outline,
        ),
      );
    }
    final voiceBanner = _buildVoiceMissingBanner(context, settings, catalog);
    if (voiceBanner != null) banners.add(voiceBanner);
    if (banners.isEmpty) return const SizedBox.shrink();
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.all(Spacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < banners.length; i++) ...[
                if (i > 0) const SizedBox(height: Spacing.sm),
                banners[i],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessageBanner(
    BuildContext context,
    String message, {
    IconData? icon,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(12),
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(Spacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 20, color: scheme.onErrorContainer),
              const SizedBox(width: Spacing.sm),
            ],
            Expanded(
              child: Text(
                message,
                style: TextStyle(color: scheme.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget? _buildVoiceMissingBanner(
    BuildContext context,
    SettingsController settings,
    TtsCatalog catalog,
  ) {
    if (!_voiceStateReady) return null;
    final detected = _detectedLanguage;
    if (detected == null) return null;
    final language = catalog.languageForCode(detected.code);
    if (language != null && language.installed) return null;
    if (settings.isVoiceBannerDismissed(detected.code)) return null;

    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final displayName = language?.displayName ?? detected.displayName;
    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(12),
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            Spacing.md, Spacing.md, Spacing.xs, Spacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.record_voice_over_outlined,
              color: scheme.onSecondaryContainer,
            ),
            const SizedBox(width: Spacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.readerVoiceMissingBanner(displayName),
                    style: TextStyle(color: scheme.onSecondaryContainer),
                  ),
                  const SizedBox(height: Spacing.sm),
                  Wrap(
                    spacing: Spacing.sm,
                    runSpacing: Spacing.xs,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () => showVoiceInstallSheet(
                          context,
                          languageName: displayName,
                        ),
                        icon: const Icon(Icons.download_outlined),
                        label: Text(l10n.installVoice),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _pickVoice(context),
                        icon: const Icon(Icons.record_voice_over_outlined),
                        label: Text(l10n.chooseVoiceAction),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: l10n.close,
              color: scheme.onSecondaryContainer,
              onPressed: () {
                unawaited(settings.dismissVoiceBanner(detected.code));
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onPlayPause(TtsService tts) async {
    if (_reader.words.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.noReadableText)),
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

  Future<void> _pickVoice(BuildContext context) async {
    await showVoicePicker(
      context,
      initialLanguageCode: _detectedLanguage?.code,
    );
    if (!mounted) return;
    await _detectAndApplyVoice(refresh: true);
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
