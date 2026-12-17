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
  initGlobalErrorHandlers();

  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    registerParserFactory(BookFormat.epub, const EpubParserFactory());
    registerParserFactory(BookFormat.txt, const TxtParserFactory());
    registerParserFactory(BookFormat.docx, const DocxParserFactory());
    registerParserFactory(BookFormat.html, const HtmlParserFactory());
    registerParserFactory(BookFormat.mobi, const MobiParserFactory());

    final repository = BookRepository();
    await repository.init();

    final settings = SettingsController();
    await settings.init();

    final cloudVoiceSettings = CloudVoiceSettings();
    await cloudVoiceSettings.init();

    final cloudTtsService = CloudTtsService(
      googleApiKey: cloudVoiceSettings.googleApiKey,
    );

    final audioHandler = await initAudioService();
    final neuralVoiceStore = NeuralVoiceStore();
    await neuralVoiceStore.refreshStatus();
    final ttsService = TtsService(
      audioHandler: audioHandler,
      cloudTts: cloudTtsService,
      voiceStore: neuralVoiceStore,
    );
    await ttsService.init();

    final catalogService = TtsCatalogService(ttsService: ttsService);
    await catalogService.refresh();

    runApp(ReadsnViewApp(
      repository: repository,
      ttsService: ttsService,
      settings: settings,
      catalogService: catalogService,
      cloudVoiceSettings: cloudVoiceSettings,
      cloudTtsService: cloudTtsService,
      neuralVoiceStore: neuralVoiceStore,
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
