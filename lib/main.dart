import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/debug_log.dart';
import 'data/book_repository.dart';
import 'l10n/gen/app_localizations.dart';
import 'models/book_format.dart';
import 'services/audio_handler.dart';
import 'services/cloud_tts_service.dart';
import 'services/cloud_voice_settings.dart';
import 'services/exit_reasons.dart';
import 'services/neural_voice_store.dart';
import 'services/settings_controller.dart';
import 'services/tts_catalog_service.dart';
import 'services/tts_service.dart';
import 'services/document_parser.dart';
import 'services/epub_parser.dart';
import 'services/txt_parser.dart';
import 'services/docx_parser.dart';
import 'services/html_parser.dart';
import 'services/mobi_parser.dart';
import 'ui/errors/error_overlay.dart';
import 'ui/library/library_screen.dart';
import 'ui/loading/loading_screen.dart';
import 'ui/onboarding/welcome_screen.dart';

final ValueNotifier<List<InitStep>> _initSteps =
    ValueNotifier<List<InitStep>>(const []);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  initGlobalErrorHandlers();
  await log.info('App starting');
  logHistoricalExitReasons(); // fire-and-forget, writes to same log

  runApp(const _AppShell());
}

class _AppShell extends StatefulWidget {
  const _AppShell();

  @override
  State<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<_AppShell> {
  bool _ready = false;
  bool _started = false;

  final BookRepository _repository = BookRepository();
  final SettingsController _settings = SettingsController();
  final CloudVoiceSettings _cloudVoiceSettings = CloudVoiceSettings();
  CloudTtsService _cloudTtsService = CloudTtsService();
  ReadsnViewAudioHandler _audioHandler = ReadsnViewAudioHandler();
  final NeuralVoiceStore _neuralVoiceStore = NeuralVoiceStore();
  TtsService? _tts;
  TtsCatalogService? _catalog;
  TtsService get _ttsService => _tts ??= TtsService(
        audioHandler: _audioHandler,
        cloudTts: _cloudTtsService,
        voiceStore: _neuralVoiceStore,
      );
  TtsCatalogService get _catalogService =>
      _catalog ??= TtsCatalogService(ttsService: _ttsService);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startInit());
  }

  Future<void> _startInit() async {
    if (_started) return;
    _started = true;
    await log.event('init', 'start');
    registerParserFactory(BookFormat.epub, const EpubParserFactory());
    registerParserFactory(BookFormat.txt, const TxtParserFactory());
    registerParserFactory(BookFormat.docx, const DocxParserFactory());
    registerParserFactory(BookFormat.html, const HtmlParserFactory());
    registerParserFactory(BookFormat.mobi, const MobiParserFactory());

    const steps = <String>[
      'Database',
      'Settings',
      'Cloud keys',
      'Audio service',
      'Voice store',
      'TTS engine',
      'Voice catalog',
    ];

    _initSteps.value = steps.map((n) => InitStep(n)).toList();

    await _runStep(0, 'Database', () async {
      await _repository.init().timeout(const Duration(seconds: 5));
      await log.event('init', 'database ok');
    });

    await _runStep(1, 'Settings', () async {
      await _settings.init().timeout(const Duration(seconds: 5));
      await log.event('init', 'settings ok');
    });

    await _runStep(2, 'Cloud keys', () async {
      await _cloudVoiceSettings.init().timeout(const Duration(seconds: 5));
      _cloudTtsService = CloudTtsService(
        googleApiKey: _cloudVoiceSettings.googleApiKey,
      );
      await log.event('init',
          'cloud keys ok (key=${_cloudVoiceSettings.googleApiKey != null ? 'present' : 'none'})');
    });

    await _runStep(3, 'Audio service', () async {
      _audioHandler =
          await initAudioService().timeout(const Duration(seconds: 5));
      await log.event('init', 'audio ok');
    });

    await _runStep(4, 'Voice store', () async {
      // First install copies the bundled Tamil voice (~60 MB) from APK
      // assets — allow longer than the usual 5 s. Later launches no-op.
      await _neuralVoiceStore
          .ensureBundledVoices()
          .timeout(const Duration(seconds: 30));
      await log.event('init', 'voice store ok');
    });

    await _runStep(5, 'TTS engine', () async {
      await _ttsService.init().timeout(const Duration(seconds: 10));
      await log.event('init', 'tts ok');
    });

    await _runStep(6, 'Voice catalog', () async {
      await _catalogService.refresh().timeout(const Duration(seconds: 5));
      await log.event('init', 'catalog ok (${_catalogService.catalog.languages.length} langs)');
    });

    await log.event('init', 'all steps done');
    if (!mounted) return;
    setState(() => _ready = true);
  }

  Future<void> _runStep(int index, String name, Future<void> Function() fn) async {
    final list = _initSteps.value.toList();
    list[index] = list[index].copyWith(status: 'running');
    _initSteps.value = list;
    await log.event('init', '$name…');
    try {
      await fn();
      list[index] = list[index].copyWith(status: 'done');
    } catch (e, st) {
      await log.error('$name failed: $e', st);
      list[index] = list[index].copyWith(status: 'done', error: '$e');
    }
    _initSteps.value = list;
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        home: ValueListenableBuilder<List<InitStep>>(
          valueListenable: _initSteps,
          builder: (context, steps, _) => LoadingScreen(
            steps: steps,
            onReady: () => setState(() => _ready = true),
          ),
        ),
      );
    }

    return ErrorOverlay(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: _repository),
            ChangeNotifierProvider.value(value: _ttsService),
            ChangeNotifierProvider.value(value: _settings),
            ChangeNotifierProvider.value(value: _catalogService),
            ChangeNotifierProvider.value(value: _cloudVoiceSettings),
            Provider.value(value: _cloudTtsService),
            ChangeNotifierProvider.value(value: _neuralVoiceStore),
          ],
          child: Consumer<SettingsController>(
            builder: (context, settings, _) {
              return MaterialApp(
                onGenerateTitle: (context) =>
                    AppLocalizations.of(context).appTitle,
                debugShowCheckedModeBanner: false,
                theme: settings.lightThemeData,
                darkTheme: settings.darkThemeData,
                themeMode: settings.materialThemeMode,
                locale: settings.locale,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: settings.onboardingSeen
                    ? const LibraryScreen()
                    : const WelcomeScreen(isFirstRun: true),
              );
            },
          ),
        ),
      ),
    );
  }
}
