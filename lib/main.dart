import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
import 'data/book_repository.dart';
import 'l10n/gen/app_localizations.dart';
import 'services/audio_handler.dart';
import 'services/settings_controller.dart';
import 'services/tts_catalog_service.dart';
import 'services/tts_service.dart';
import 'ui/library/library_screen.dart';
import 'ui/onboarding/welcome_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final repository = BookRepository();
  await repository.init();

  final settings = SettingsController();
  await settings.init();

  final audioHandler = await initAudioService();
  final ttsService = TtsService(audioHandler: audioHandler);
  await ttsService.init();

  final catalogService = TtsCatalogService(ttsService: ttsService);
  await catalogService.refresh();

  runApp(ReadAloudApp(
    repository: repository,
    ttsService: ttsService,
    settings: settings,
    catalogService: catalogService,
  ));
}

class ReadAloudApp extends StatelessWidget {
  const ReadAloudApp({
    super.key,
    required this.repository,
    required this.ttsService,
    required this.settings,
    required this.catalogService,
  });

  final BookRepository repository;
  final TtsService ttsService;
  final SettingsController settings;
  final TtsCatalogService catalogService;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: repository),
        ChangeNotifierProvider.value(value: ttsService),
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: catalogService),
        ChangeNotifierProvider(create: (_) => ThemeController()),
      ],
      child: Consumer2<ThemeController, SettingsController>(
        builder: (context, theme, settings, _) {
          return MaterialApp(
            onGenerateTitle: (context) =>
                AppLocalizations.of(context).appTitle,
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: theme.darkThemeData,
            themeMode: theme.themeMode,
            locale: settings.locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Consumer<SettingsController>(
              builder: (context, settings, _) {
                return settings.onboardingSeen
                    ? const LibraryScreen()
                    : const WelcomeScreen(isFirstRun: true);
              },
            ),
          );
        },
      ),
    );
  }
}
