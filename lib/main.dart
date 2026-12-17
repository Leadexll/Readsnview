import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'data/book_repository.dart';
import 'l10n/gen/app_localizations.dart';
import 'models/book_format.dart';
import 'services/audio_handler.dart';
import 'services/cloud_tts_service.dart';
import 'services/cloud_voice_settings.dart';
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

  runApp(const _AppShell());
}

class _AppShell extends StatefulWidget {
  const _AppShell();

  @override
  State<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<_AppShell> {
  bool _ready = false;
  late final BookRepository _repository;
  late final SettingsController _settings;
  late final CloudVoiceSettings _cloudVoiceSettings;
  late final CloudTtsService _cloudTtsService;
  late final ReadsnViewAudioHandler _audioHandler;
  late final NeuralVoiceStore _neuralVoiceStore;
  late final TtsService _ttsService;
  late final TtsCatalogService _catalogService;

  @override
  void initState() {
    super.initState();
    _repository = BookRepository();
    _settings = SettingsController();
    _cloudVoiceSettings = CloudVoiceSettings();
    _cloudTtsService = CloudTtsService();
    _audioHandler = ReadsnViewAudioHandler();
    _neuralVoiceStore = NeuralVoiceStore();
    _ttsService = TtsService(audioHandler: _audioHandler);
    _catalogService = TtsCatalogService(ttsService: _ttsService);

    // Init after the first frame so the loading screen is visible.
    WidgetsBinding.instance.addPostFrameCallback((_) => _startInit());
  }

  Future<void> _startInit() async {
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

    // 1. Database
    await _runStep(0, () async {
      await _repository.init().timeout(const Duration(seconds: 5));
    });

    // 2. Settings
    await _runStep(1, () async {
      await _settings.init().timeout(const Duration(seconds: 5));
    });

    // 3. Cloud keys
    await _runStep(2, () async {
      await _cloudVoiceSettings.init().timeout(const Duration(seconds: 5));
      _cloudTtsService = CloudTtsService(
        googleApiKey: _cloudVoiceSettings.googleApiKey,
      );
    });

    // 4. Audio service
    await _runStep(3, () async {
      _audioHandler =
          await initAudioService().timeout(const Duration(seconds: 5));
    });

    // 5. Voice store
    await _runStep(4, () async {
      _neuralVoiceStore = NeuralVoiceStore();
      await _neuralVoiceStore.refreshStatus().timeout(const Duration(seconds: 5));
    });

    // 6. TTS engine
    await _runStep(5, () async {
      _ttsService = TtsService(
        audioHandler: _audioHandler,
        cloudTts: _cloudTtsService,
        voiceStore: _neuralVoiceStore,
      );
      await _ttsService.init().timeout(const Duration(seconds: 10));
    });

    // 7. Voice catalog
    await _runStep(6, () async {
      _catalogService = TtsCatalogService(ttsService: _ttsService);
      await _catalogService.refresh().timeout(const Duration(seconds: 5));
    });

    if (!mounted) return;
    setState(() => _ready = true);
  }

  Future<void> _runStep(int index, Future<void> Function() fn) async {
    final list = _initSteps.value.toList();
    list[index] = list[index].copyWith(status: 'running');
    _initSteps.value = list;
    try {
      await fn();
      list[index] = list[index].copyWith(status: 'done');
    } catch (e) {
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
    );
  }
}
