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
import 'ui/onboarding/welcome_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  initGlobalErrorHandlers();

  registerParserFactory(BookFormat.epub, const EpubParserFactory());
  registerParserFactory(BookFormat.txt, const TxtParserFactory());
  registerParserFactory(BookFormat.docx, const DocxParserFactory());
  registerParserFactory(BookFormat.html, const HtmlParserFactory());
  registerParserFactory(BookFormat.mobi, const MobiParserFactory());

  // Init every service individually, each with a 5 s timeout so a hang
  // never black-screens the app.

  BookRepository? repository;
  try {
    repository = BookRepository();
    await repository.init().timeout(const Duration(seconds: 5));
  } catch (e, st) {
    reportError(e, st, source: 'repository');
  }

  SettingsController? settings;
  try {
    settings = SettingsController();
    await settings.init().timeout(const Duration(seconds: 5));
  } catch (e, st) {
    reportError(e, st, source: 'settings');
  }

  CloudVoiceSettings? cloudVoiceSettings;
  CloudTtsService? cloudTtsService;
  try {
    cloudVoiceSettings = CloudVoiceSettings();
    await cloudVoiceSettings.init().timeout(const Duration(seconds: 5));
    cloudTtsService = CloudTtsService(
      googleApiKey: cloudVoiceSettings.googleApiKey,
    );
  } catch (e, st) {
    reportError(e, st, source: 'cloudVoiceSettings');
  }

  ReadsnViewAudioHandler? audioHandler;
  try {
    audioHandler = await initAudioService().timeout(const Duration(seconds: 5));
  } catch (e, st) {
    reportError(e, st, source: 'audio');
  }

  NeuralVoiceStore? neuralVoiceStore;
  try {
    neuralVoiceStore = NeuralVoiceStore();
    await neuralVoiceStore.refreshStatus().timeout(const Duration(seconds: 5));
  } catch (e, st) {
    reportError(e, st, source: 'voiceStore');
  }

  TtsService? ttsService;
  try {
    ttsService = TtsService(
      audioHandler: audioHandler ?? ReadsnViewAudioHandler(),
      cloudTts: cloudTtsService,
      voiceStore: neuralVoiceStore ?? NeuralVoiceStore(),
    );
    await ttsService.init().timeout(const Duration(seconds: 5));
  } catch (e, st) {
    reportError(e, st, source: 'tts');
  }

  TtsCatalogService? catalogService;
  try {
    catalogService = TtsCatalogService(
        ttsService: ttsService ?? TtsService(
      audioHandler: audioHandler ?? ReadsnViewAudioHandler(),
    ));
    await catalogService.refresh().timeout(const Duration(seconds: 5));
  } catch (e, st) {
    reportError(e, st, source: 'catalog');
  }

  runZonedGuarded(() {
    runApp(ReadsnViewApp(
      repository: repository ?? BookRepository(),
      ttsService: ttsService ?? TtsService(
        audioHandler: audioHandler ?? ReadsnViewAudioHandler(),
      ),
      settings: settings ?? SettingsController(),
      catalogService: catalogService ?? TtsCatalogService(
        ttsService: ttsService ?? TtsService(
          audioHandler: audioHandler ?? ReadsnViewAudioHandler(),
        ),
      ),
      cloudVoiceSettings: cloudVoiceSettings ?? CloudVoiceSettings(),
      cloudTtsService: cloudTtsService ?? CloudTtsService(),
      neuralVoiceStore: neuralVoiceStore ?? NeuralVoiceStore(),
    ));
  }, (Object error, StackTrace stack) {
    reportError(error, stack, source: 'zone');
  });
}

class ReadsnViewApp extends StatelessWidget {
  const ReadsnViewApp({
    super.key,
    required this.repository,
    required this.ttsService,
    required this.settings,
    required this.catalogService,
    required this.cloudVoiceSettings,
    required this.cloudTtsService,
    required this.neuralVoiceStore,
  });

  final BookRepository repository;
  final TtsService ttsService;
  final SettingsController settings;
  final TtsCatalogService catalogService;
  final CloudVoiceSettings cloudVoiceSettings;
  final CloudTtsService cloudTtsService;
  final NeuralVoiceStore neuralVoiceStore;

  @override
  Widget build(BuildContext context) {
    return ErrorOverlay(
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: repository),
          ChangeNotifierProvider.value(value: ttsService),
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: catalogService),
          ChangeNotifierProvider.value(value: cloudVoiceSettings),
          Provider.value(value: cloudTtsService),
          ChangeNotifierProvider.value(value: neuralVoiceStore),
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
