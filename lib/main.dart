import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
import 'data/book_repository.dart';
import 'services/tts_service.dart';
import 'services/audio_handler.dart';
import 'ui/library/library_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final repository = BookRepository();
  await repository.init();

  final audioHandler = await initAudioService();
  final ttsService = TtsService(audioHandler: audioHandler);
  await ttsService.init();

  runApp(ReadAloudApp(
    repository: repository,
    ttsService: ttsService,
  ));
}

class ReadAloudApp extends StatelessWidget {
  const ReadAloudApp({
    super.key,
    required this.repository,
    required this.ttsService,
  });

  final BookRepository repository;
  final TtsService ttsService;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: repository),
        ChangeNotifierProvider.value(value: ttsService),
        ChangeNotifierProvider(create: (_) => ThemeController()),
      ],
      child: Consumer<ThemeController>(
        builder: (context, theme, _) {
          return MaterialApp(
            title: 'ReadAloud',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: theme.darkThemeData,
            themeMode: theme.themeMode,
            home: const LibraryScreen(),
          );
        },
      ),
    );
  }
}
