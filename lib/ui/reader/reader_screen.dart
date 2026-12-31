import 'dart:async';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:provider/provider.dart';

import '../../core/debug_log.dart';
import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../data/book_repository.dart';
import '../../models/book.dart';
import '../../models/book_format.dart';
import '../../models/word_token.dart';
import '../../models/content_block.dart';
import '../../services/language_detector.dart';
import '../../services/neural_voice_store.dart';
import '../../services/ocr_service.dart';
import '../../services/pdf_word_service.dart';
import '../../services/settings_controller.dart';
import '../../services/tts_catalog.dart';
import '../../services/tts_catalog_service.dart';
import '../../services/tts_service.dart';
import '../../services/document_parser.dart';
import '../../services/document_tokenizer.dart';
import '../voices/unified_voice_sheet.dart';
import '../voices/voice_install_sheet.dart';
import 'plain_text_reader.dart';
import 'reader_controller.dart';
import 'reader_controls.dart';
import 'rich_document_view.dart';

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.book});
  final Book book;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen>
    with WidgetsBindingObserver {
  final PdfViewerController _pdfController = PdfViewerController();

  // A single delegate instance — recreating it every build makes pdfrx
  // recompute layouts and flicker.
  final PdfViewerSizeDelegateProviderLegacy _sizeDelegate =
      PdfViewerSizeDelegateProviderLegacy(
    calculateInitialZoom:
        (document, controller, fitZoom, coverZoom) => fitZoom,
  );

  late final ReaderController _reader;
  bool _showControls = true;
  bool _loadingText = true;
  int _loadingPage = 0;
  int _loadingTotalPages = 0;
  String? _textError;
  bool _noTextLayer = false;
  int? _shownPage;
  DetectedLanguage? _detectedLanguage;
  bool _voiceStateReady = false;
  String? _appliedVoiceKey;

  // Auto-follow of the dictating page. Turned off while the user pans or
  // zooms; turned back on by the Current button.
  bool _follow = true;

  // Bumped to force the text reader to re-jump to the current word.
  int _jumpToken = 0;

  // Parsed document blocks for non-PDF formats.
  List<ContentBlock> _textBlocks = const [];

  // 2-second hold gesture (hold ring) that seeks to a word.
  Offset? _holdPosition;
  ValueNotifier<double>? _holdProgress;
  Timer? _holdTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reader = ReaderController(book: widget.book);
    _reader.addListener(_onReaderChanged);
    if (!widget.book.format.isPdf) {
      unawaited(_loadTextBook());
    }
  }

  @override
  void dispose() {
    _cancelHold();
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
    await log.event('reader', 'pdf loaded pages=${document.pages.length}');
    _reader.setDocument(document);
    setState(() {
      _loadingText = true;
      _loadingPage = 0;
      _loadingTotalPages = document.pages.length;
      _textError = null;
      _noTextLayer = false;
    });
    try {
      await _extractAllWords(document);
      if (!mounted) return;
      // Restore last position.
      final start =
          widget.book.lastWordIndex.clamp(0, _reader.words.length - 1);
      // If the user already started playback from the progressively
      // extracted prefix, don't reset position/voice wiring under them.
      final isPlaying =
          context.read<TtsService>().state == TtsState.playing;
      if (!isPlaying) {
        _reader.setCurrentWordIndex(start, notify: true);
        _follow = true;
        _wireTts(start);
      }
      if (_reader.words.isEmpty) {
        setState(() {
          _noTextLayer = true;
          _loadingText = false;
        });
      } else {
        setState(() {
          _loadingText = false;
        });
        if (!isPlaying) {
          // Jump to last position.
          WidgetsBinding.instance
              .addPostFrameCallback((_) => _scrollToCurrentWord());
          unawaited(_detectAndApplyVoice(refresh: true));
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingText = false;
        _textError = '$e';
      });
    }
  }

  Future<void> _extractAllWords(PdfDocument document, {bool forceOcrOverride = false}) async {
    final all = <WordToken>[];
    final byPage = <int, List<WordToken>>{};
    var sentenceIndex = 0;
    var globalIndex = 0;
    // OCR for broken-Tamil PDF pages (offline Tesseract only). Book-level
    // latch: once one page of this book needed OCR (same legacy font
    // throughout), force OCR for every remaining Tamil page instead of
    // re-deciding heuristics per page. The setting forces it from page 1.
    final ocr = OcrService();
    var forceOcrForBook = forceOcrOverride || context.read<SettingsController>().forceTamilOcr;
    var ocrPages = 0;
    var textLayerPages = 0;
    for (var pageNum = 1; pageNum <= document.pages.length; pageNum++) {
      final pageWords = await PdfWordService.extractPage(
        document: document,
        pageNumber: pageNum,
        startIndex: globalIndex,
        startSentenceIndex: sentenceIndex,
        ocr: ocr,
        forceOcr: forceOcrForBook,
      );
      if (pageWords.usedOcr) {
        ocrPages++;
        if (!forceOcrForBook) {
          forceOcrForBook = true;
          unawaited(log.event(
              'reader', 'book OCR latch ON at page $pageNum (remaining Tamil pages will be OCR\'d)'));
        }
      } else if (pageWords.words.isNotEmpty) {
        textLayerPages++;
      }
      byPage[pageNum] = pageWords.words;
      all.addAll(pageWords.words);
      if (pageWords.words.isNotEmpty) {
        globalIndex = pageWords.words.last.index + 1;
        sentenceIndex = pageWords.words.last.sentenceIndex + 1;
      }
      if (!mounted) return;
      setState(() => _loadingPage = pageNum);
      // Publish extracted pages progressively so the reader (and playback
      // of the already-extracted prefix) is usable while later pages —
      // e.g. slow on-device OCR pages — are still processing.
      if (pageWords.words.isNotEmpty) {
        _reader.setWords(List<WordToken>.of(all), Map.of(byPage));
        // Keep the view on the reading position as new pages publish.
        _scrollToCurrentWord();
      }
      // Yield to UI every few pages.
      if (pageNum % 3 == 0) {
        await Future<void>.delayed(Duration.zero);
      }
    }
    _reader.setWords(all, byPage);
    await log.event('reader',
        'extraction complete: $ocrPages OCR pages, $textLayerPages text-layer pages, ${all.length} words');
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
    // TTS callbacks (word changes, seek) can fire after this screen is
    // disposed; State.context is null then and context.read crashes.
    if (!mounted) return;
    context.read<BookRepository>().updateProgress(
          widget.book.id,
          lastWordIndex: index,
          totalWords: _reader.words.length,
        );
  }

  /// Wires the TTS service to the reader for the current word list.
  void _wireTts(int startWordIndex) {
    final tts = context.read<TtsService>();
    final settings = context.read<SettingsController>();
    tts.applyPronunciation = settings.applyPronunciations;
    tts.load(
      words: _reader.words,
      startWordIndex: startWordIndex,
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
    tts.onPlaybackError = (message) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    };
  }

  /// Loads a non-PDF document (TXT/HTML/DOCX/EPUB/MOBI) into word tokens and blocks.
  Future<void> _loadTextBook() async {
    await log.event('reader', 'text book format=${widget.book.format.name}');
    try {
      final parser = getParserForFormat(widget.book.format);
      final blocks = await parser.parse(widget.book.path);
      await log.event('reader', 'parsed blocks=${blocks.length}');
      final words = DocumentTokenizer.tokenize(blocks);
      if (!mounted) return;
      _reader.setWords(words, const <int, List<WordToken>>{});
      final start = widget.book.lastWordIndex
          .clamp(0, words.isEmpty ? 0 : words.length - 1);
      _reader.setCurrentWordIndex(start, notify: true);
      _follow = true;
      _wireTts(start);
      if (words.isEmpty) {
        setState(() {
          _noTextLayer = true;
          _loadingText = false;
        });
      } else {
        setState(() {
          _loadingText = false;
          _textBlocks = blocks;
        });
        unawaited(_detectAndApplyVoice(refresh: true));
      }
    } catch (e, st) {
      await log.error('Text book load failed: $e', st);
      if (!mounted) return;
      setState(() {
        _loadingText = false;
        _textError = '$e';
      });
    }
  }

  void _onTextWordTap(int index) {
    final tts = context.read<TtsService>();
    tts.jumpToWord(index);
    _reader.setCurrentWordIndex(index, notify: true);
    _saveProgress(index);
  }

  void _onTextWordLongPress(int index) {
    final words = _reader.words;
    if (index < 0 || index >= words.length) return;
    _showPronunciationActions(words[index].text);
  }

  void _onTextUserScroll() {
    if (_follow) setState(() => _follow = false);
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

  bool _isNeuralLanguage(String? code) => code == 'en' || code == 'ta';

  Future<void> _detectAndApplyVoice({bool refresh = false}) async {
    final words = _reader.words;
    if (words.isEmpty) return;
    final detected = LanguageDetector.detect(_languageSample(words));
    if (!mounted) return;

    final settings = context.read<SettingsController>();
    final tts = context.read<TtsService>();

    if (detected?.code != _detectedLanguage?.code) {
      _detectedLanguage = detected;
      _appliedVoiceKey = null;
      _voiceStateReady = false;
    }

    final code = detected?.code;

    // 1) Offline neural voice (English / Tamil only).
    if (_isNeuralLanguage(code)) {
      tts.configureNeural(
        languageCode: code!,
        sid: settings.neuralVoiceSidFor(code),
      );
      unawaited(tts.prewarmNeural());
      _appliedVoiceKey = 'neural:$code:${settings.neuralVoiceSidFor(code)}';
      await settings.addRecentLanguage(code);
      if (!mounted) return;
      setState(() => _voiceStateReady = true);
      return;
    }

    // 2) System voices for anything else.
    tts.disableNeural();
    final catalogService = context.read<TtsCatalogService>();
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

  void _scrollToCurrentWord({bool force = false}) {
    if (!widget.book.format.isPdf) return; // Text reader follows itself.
    final word = _reader.currentWord;
    if (word == null) return;
    if (!force && !_follow) return;
    if (!_pdfController.isReady) return;
    // Keep the page still: only switch to another page, never pan or zoom
    // within a page. Panning/zooming happens via the viewer's own gestures.
    if (_shownPage == word.pageNumber) return;
    try {
      _pdfController.goToPage(
        pageNumber: word.pageNumber,
        duration: Duration.zero,
      );
      _shownPage = word.pageNumber;
    } catch (_) {
      // Best-effort; page may not be laid out yet — next word or Current
      // button press will retry.
    }
  }

  Future<void> _reloadWithForcedOcr() async {
    final document = _reader.document;
    if (document == null) return;
    await log.event('reader', 'manual reload with forced OCR');
    final tts = context.read<TtsService>();
    await tts.stop();
    final startWord = _reader.currentWordIndex;
    _reader.setWords(const [], const {});
    setState(() {
      _loadingText = true;
      _loadingPage = 0;
      _loadingTotalPages = document.pages.length;
      _textError = null;
      _noTextLayer = false;
    });
    try {
      await _extractAllWords(document, forceOcrOverride: true);
      if (!mounted) return;
      setState(() => _loadingText = false);
      if (_reader.words.isEmpty) {
        setState(() => _noTextLayer = true);
        return;
      }
      final clamped = startWord.clamp(0, _reader.words.length - 1);
      tts.load(
        words: _reader.words,
        startWordIndex: clamped,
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
      tts.onPlaybackError = (message) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      };
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Reloaded this book with OCR.')),
        );
      }
    } catch (e) {
      await log.error('reader reload OCR failed: $e');
      if (!mounted) return;
      setState(() {
        _loadingText = false;
        _textError = '$e';
      });
    }
  }

  /// Runs Tesseract OCR on the current page and shows the result next to
  /// the extracted text layer, so a broken extraction can be compared
  /// before the OCR text is fed to TTS. Also logged for the debug log.
  Future<void> _showOcrPreview() async {
    final document = _reader.document;
    if (document == null || document.pages.isEmpty) return;
    final pageNum = (_reader.currentWord?.pageNumber ?? _reader.currentPage)
        .clamp(1, document.pages.length)
        .toInt();
    final page = document.pages[pageNum - 1];
    final extracted = (_reader.wordsByPage[pageNum] ?? const <WordToken>[])
        .map((w) => w.text)
        .join(' ');
    final future = PdfWordService.ocrPage(
      OcrService(),
      page,
      pageText: extracted,
      languageHint: 'ta',
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final l10n = ctx.l10n;
        return AlertDialog(
          title: Text('${l10n.ocrPreviewTitle} · page $pageNum'),
          content: SizedBox(
            width: double.maxFinite,
            child: FutureBuilder<
                ({String text, List<OcrWordBox> boxes, int imageWidth, int imageHeight})?>(
              future: future,
              builder: (ctx, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Text('${snapshot.error}');
                }
                final result = snapshot.data;
                return SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l10n.ocrPreviewTitle,
                          style: Theme.of(ctx).textTheme.titleSmall),
                      const SizedBox(height: Spacing.xs),
                      SelectableText(
                          result != null && result.text.isNotEmpty
                              ? result.text
                              : '—'),
                      const Divider(height: Spacing.lg),
                      Text(l10n.ocrPreviewExtracted,
                          style: Theme.of(ctx).textTheme.titleSmall),
                      const SizedBox(height: Spacing.xs),
                      SelectableText(extracted.isEmpty ? '—' : extracted),
                    ],
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _reloadWithForcedOcr();
              },
              child: const Text('Reload with OCR'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.welcomeClose),
            ),
          ],
        );
      },
    );
  }

  void _jumpToCurrent() {
    setState(() => _follow = true);
    if (widget.book.format.isPdf) {
      _scrollToCurrentWord(force: true);
    } else {
      setState(() => _jumpToken++);
    }
  }

  void _handleTap(PdfViewerGeneralTapHandlerDetails tap, BuildContext ctx) {
    // Tap on a word jumps to it and plays from there.
    final word = _hitTestWord(tap.localPosition);
    if (word != null) {
      final tts = ctx.read<TtsService>();
      tts.jumpToWord(word.index);
      _reader.setCurrentWordIndex(word.index, notify: true);
      _saveProgress(word.index);
      return;
    }
    // Tap on empty space toggles the controls.
    setState(() => _showControls = !_showControls);
  }

  /// Long-press on a word offers "Add pronunciation" (a shorter gesture than
  /// the 2 s hold which seeks). Cancels the hold ring so it doesn't also seek.
  void _handleWordLongPress(PdfViewerGeneralTapHandlerDetails tap) {
    _cancelHold();
    final word = _hitTestWord(tap.localPosition);
    if (word == null) return;
    _showPronunciationActions(word.text);
  }

  void _showPronunciationActions(String word) {
    final settings = context.read<SettingsController>();
    final hasEntry = settings.hasPronunciation(word);
    final existing = settings.pronunciationFor(word);
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        final sheetL10n = sheetContext.l10n;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasEntry ? '$word → $existing' : word,
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
                const SizedBox(height: Spacing.sm),
                ListTile(
                  leading: const Icon(Icons.translate),
                  title: Text(hasEntry
                      ? sheetL10n.editPronunciation
                      : sheetL10n.addPronunciation),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await _addPronunciationDialog(context, word);
                  },
                ),
                if (hasEntry)
                  ListTile(
                    leading: const Icon(Icons.delete_outline),
                    title: Text(sheetL10n.removePronunciation),
                    onTap: () async {
                      Navigator.pop(sheetContext);
                      await settings.removePronunciation(word);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(sheetL10n.pronunciationRemoved)),
                        );
                      }
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _addPronunciationDialog(
      BuildContext context, String word) async {
    final l10n = context.l10n;
    final settings = context.read<SettingsController>();
    final controller = TextEditingController(
      text: settings.hasPronunciation(word)
          ? settings.pronunciationFor(word)
          : word,
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final dialogL10n = dialogContext.l10n;
        return AlertDialog(
          title: Text(dialogL10n.addPronunciation),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: dialogL10n.pronunciationReplacementLabel,
              hintText: dialogL10n.pronunciationReplacementHint,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(dialogL10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(dialogL10n.save),
            ),
          ],
        );
      },
    );
    if (saved == true) {
      final replacement = controller.text.trim();
      controller.dispose();
      if (!context.mounted) return;
      if (replacement.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.pronunciationInvalid)),
        );
        return;
      }
      await settings.addPronunciation(word, replacement);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.pronunciationSaved)),
        );
      }
    }
  }

  void _cancelHold() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _holdProgress = null;
    _holdPosition = null;
    if (mounted) setState(() {});
  }

  void _startHold(Offset position) {
    _cancelHold();
    final stopwatch = Stopwatch()..start();
    _holdPosition = position;
    final progress = ValueNotifier<double>(0);
    _holdProgress = progress;
    const duration = Duration(seconds: 2);
    if (mounted) setState(() {});
    _holdTimer = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      final fraction =
          (stopwatch.elapsedMilliseconds / duration.inMilliseconds)
              .clamp(0.0, 1.0);
      progress.value = fraction;
      if (fraction >= 1.0) _completeHold();
    });
  }

  void _completeHold() {
    _holdTimer?.cancel();
    _holdTimer = null;
    final position = _holdPosition;
    _holdProgress = null;
    _holdPosition = null;
    if (!mounted) return;
    setState(() {});
    if (position == null) return;
    final word = _hitTestWord(position);
    if (word == null) return;
    final tts = context.read<TtsService>();
    tts.jumpToWord(word.index);
    _reader.setCurrentWordIndex(word.index, notify: true);
    _saveProgress(word.index);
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
      // Hit-testing is best-effort.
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
    final settings = context.watch<SettingsController>();
    final themeMode = settings.appThemeMode;
    final l10n = context.l10n;
    final catalogService = context.watch<TtsCatalogService>();

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: _showControls
          ? AppBar(
              title: Text(widget.book.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                if (widget.book.format.isPdf)
                  IconButton(
                    icon: const Icon(Icons.document_scanner_outlined),
                    tooltip: l10n.ocrPreviewTitle,
                    onPressed: _showOcrPreview,
                  ),
                if (_reader.currentWord != null)
                  IconButton(
                    icon: Icon(_follow
                        ? Icons.my_location
                        : Icons.my_location_outlined),
                    tooltip: l10n.jumpToCurrentWord,
                    onPressed: _jumpToCurrent,
                  ),
              ],
            )
          : null,
      body: Stack(
        children: [
          if (widget.book.format.isPdf)
          Listener(
            behavior: HitTestBehavior.deferToChild,
            onPointerDown: (e) => _startHold(e.position),
            onPointerMove: (e) {
              final started = _holdPosition;
              if (started == null) return;
              if ((e.position - started).distance > 12) _cancelHold();
            },
            onPointerUp: (_) => _cancelHold(),
            onPointerCancel: (_) => _cancelHold(),
            child: PdfViewer.file(
              widget.book.path,
              controller: _pdfController,
              params: PdfViewerParams(
                backgroundColor: _readerBackground(themeMode),
                // Continuous free scroll (paging defaults to null = no snap),
                // freely pannable and pinch-zoomable.
                panEnabled: true,
                scaleEnabled: true,
                sizeDelegateProvider: _sizeDelegate,
                // NOTE: no onInteractionStart follow-disable. Interactions
                // include plain taps (word seek, hold-to-seek), which used
                // to silently kill auto-follow for the whole session and
                // strand the view on the opening page. Follow now stays
                // on until the user toggles it off with the target button.
                onGeneralTap: (viewerContext, controller, tap) {
                  switch (tap.type) {
                    case PdfViewerGeneralTapType.tap:
                      _handleTap(tap, viewerContext);
                      return true;
                    case PdfViewerGeneralTapType.longPress:
                      // Long-press offers "Add pronunciation" for the word
                      // under the finger; the 2s hold ring still drives seek.
                      _handleWordLongPress(tap);
                      return true;
                    default:
                      return false;
                  }
                },
                onViewerReady: (document, controller) async {
                  await _onDocumentLoaded(document);
                },
                pageOverlaysBuilder: (context, pageRect, page) {
                  return [_buildHighlightOverlay(context, pageRect, page)];
                },
                onPageChanged: (pageNumber) {
                  _shownPage = pageNumber;
                  _reader.setCurrentPage(pageNumber ?? 1);
                },
              ),
            ),
          )
            else if (settings.useSafeReader)
              PlainTextReader(
                blocks: _textBlocks,
                words: _reader.words,
                currentWordIndex: _reader.currentWordIndex,
                title: widget.book.title,
                onWordTap: _onTextWordTap,
                onWordLongPress: _onTextWordLongPress,
              )
            else
              RichDocumentView(
                blocks: _textBlocks,
                words: _reader.words,
                currentWordIndex: _reader.currentWordIndex,
                follow: _follow,
                jumpToken: _jumpToken,
                onWordTap: _onTextWordTap,
                onUserScroll: _onTextUserScroll,
              ),
          if (_holdProgress != null)
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder<double>(
                  valueListenable: _holdProgress!,
                  builder: (context, progress, _) =>
                      CustomPaint(
                    painter: _HoldRingPainter(
                      position: _holdPosition ?? Offset.zero,
                      progress: progress,
                    ),
                    size: Size.infinite,
                  ),
                ),
              ),
            ),
          if (_loadingText)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LinearProgressIndicator(
                    value: _loadingTotalPages > 0
                        ? _loadingPage / _loadingTotalPages
                        : null,
                  ),
                  if (_loadingTotalPages > 0)
                    Container(
                      width: double.infinity,
                      color: Theme.of(context).colorScheme.surfaceContainer,
                      padding: const EdgeInsets.symmetric(
                          horizontal: Spacing.md, vertical: Spacing.xs),
                      child: Text(
                        context.l10n.extractingTextPage(
                          _loadingPage,
                          _loadingTotalPages,
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
          _buildTopBanners(context, settings, catalogService.catalog),
          if (tts.state == TtsState.playing)
            _buildTextBeingReadPanel(context, tts),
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
              totalWords: _reader.words.length,
              onSeekWord: (i) => unawaited(tts.jumpToWord(i)),
              preparing: tts.preparing,
            )
          : null,
    );
  }

  Color _readerBackground(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.light:
        return const Color(0xFFF2F2F2);
      case AppThemeMode.blackWhite:
        return const Color(0xFFFFFFFF);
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
    final isPdf = widget.book.format.isPdf;
    // For text documents, suggest flipping Safe Reader when a file fails
    // to open or yields no readable text (the other rendering path may cope).
    final safeReaderSuggestion = isPdf
        ? ''
        : '\n${settings.useSafeReader
            ? context.l10n.trySafeReaderOff
            : context.l10n.trySafeReaderOn}';
    if (_noTextLayer) {
      banners.add(
        _buildMessageBanner(
          context,
          isPdf
              ? context.l10n.noTextLayerBanner
              : context.l10n.noReadableText + safeReaderSuggestion,
          icon: Icons.info_outline,
        ),
      );
    }
    if (_textError != null) {
      banners.add(
        _buildMessageBanner(
          context,
          isPdf
              ? context.l10n.errorReadingPdf(_textError!)
              : context.l10n.errorReadingDocument(_textError!) +
                  safeReaderSuggestion,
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

  Widget _buildTextBeingReadPanel(BuildContext context, TtsService tts) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final text = tts.currentUtterance;
    if (text.isEmpty) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(Spacing.md, 0, Spacing.md, Spacing.md),
          padding: const EdgeInsets.symmetric(
              horizontal: Spacing.md, vertical: Spacing.sm),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.record_voice_over,
                      size: 16, color: scheme.primary),
                  const SizedBox(width: Spacing.xs),
                  Text(
                    l10n.textBeingRead,
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: Spacing.xs),
              Text(
                text,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: scheme.onSurface),
              ),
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
    // Neural languages are bundled; no system voice is required.
    if (_isNeuralLanguage(detected.code)) return null;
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
                          languageCode: _detectedLanguage?.code ?? '',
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
      tts.applyPronunciation = context.read<SettingsController>().applyPronunciations;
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
      tts.onPlaybackError = (message) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      };
      try {
        await tts.play();
        final engineWarning = tts.engineWarning;
        if (engineWarning != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(engineWarning)),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Playback error: $e')),
          );
        }
      }
    }
  }

  Future<void> _pickVoice(BuildContext context) async {
    // Refresh disk status before opening the sheet so downloaded voices
    // show as "available offline" after a close/reopen.
    context.read<NeuralVoiceStore>().refreshStatus();
    await showUnifiedVoiceSheet(
      context,
      languageCode: _detectedLanguage?.code ?? '',
    );
    if (!mounted) return;
    await _detectAndApplyVoice(refresh: true);
  }
}

class _HoldRingPainter extends CustomPainter {
  const _HoldRingPainter({required this.position, required this.progress});

  final Offset position;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = position;
    const radius = 22.0;

    final trackPaint = Paint()
      ..color = Colors.black.withOpacity(0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    canvas.drawCircle(center, radius, trackPaint);

    final arcPaint = Paint()
      ..color = Colors.black.withOpacity(0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCenter(center: center, width: radius * 2, height: radius * 2),
      -1.5707963,
      6.2831853 * progress.clamp(0.0, 1.0),
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _HoldRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.position != position;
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
