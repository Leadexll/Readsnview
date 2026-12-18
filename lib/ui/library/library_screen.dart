import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../../core/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../data/book_repository.dart';
import '../../models/book.dart';
import '../../models/book_format.dart';
import '../../services/settings_controller.dart';
import '../reader/reader_screen.dart';
import '../settings/debug_log_screen.dart';
import '../settings/settings_screen.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  @override
  void initState() {
    super.initState();
    _initShareIntent();
  }

  void _initShareIntent() {
    // Handle "Open with / Share to" when the app is launched cold.
    ReceiveSharingIntent.instance.getInitialMedia().then((items) {
      if (items.isNotEmpty) _importShared(items);
      ReceiveSharingIntent.instance.reset();
    });
    // Handle when the app is already running.
    ReceiveSharingIntent.instance.getMediaStream().listen((items) {
      if (items.isNotEmpty) _importShared(items);
      ReceiveSharingIntent.instance.reset();
    });
  }

  Future<void> _importShared(List<SharedMediaFile> items) async {
    final repo = context.read<BookRepository>();
    for (final item in items) {
      final path = item.path;
      if (bookFormatFromPath(path) != null) {
        final book = await repo.addBook(path);
        if (mounted) _openBook(book);
        return;
      }
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.unsupportedFileFormat)),
      );
    }
  }

  Future<void> _importFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: kSupportedImportExtensions,
    );
    if (result == null || result.files.single.path == null) return;
    final path = result.files.single.path!;
    if (!mounted) return;
    final book = await context.read<BookRepository>().addBook(path);
    if (mounted) _openBook(book);
  }

  void _openBook(Book book) {
    final repo = context.read<BookRepository>();
    if (!repo.fileExists(book)) {
      final l10n = context.l10n;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.fileNotFound),
          action: SnackBarAction(
            label: l10n.remove,
            onPressed: () => repo.removeBook(book.id),
          ),
        ),
      );
      return;
    }
    repo.markOpened(book.id);
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ReaderScreen(book: book)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<BookRepository>();
    final books = repo.books;
    final continueBook = repo.continueReading;
    final settings = context.watch<SettingsController>();
    final l10n = context.l10n;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.bug_report_outlined),
            tooltip: 'Debug log',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const DebugLogScreen(),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.color_lens_outlined),
            tooltip: l10n.themeTooltip,
            onPressed: () => _showThemeSheet(context, settings),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: l10n.settingsTooltip,
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SettingsScreen(),
                ),
              );
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _importFile,
        icon: const Icon(Icons.add),
        label: Text(l10n.importButton),
      ),
      body: books.isEmpty
          ? _EmptyState(onImport: _importFile)
          : CustomScrollView(
              slivers: [
                if (continueBook != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                          Spacing.md, Spacing.md, Spacing.md, 0),
                      child: _ContinueReadingCard(
                        book: continueBook,
                        onTap: () => _openBook(continueBook),
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                      Spacing.md, Spacing.lg, Spacing.md, 100),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: Spacing.md,
                      crossAxisSpacing: Spacing.md,
                      childAspectRatio: 0.68,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final book = books[index];
                        return _BookCard(
                          book: book,
                          onTap: () => _openBook(book),
                          onLongPress: () => _showBookMenu(context, book),
                        );
                      },
                      childCount: books.length,
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  void _showThemeSheet(BuildContext context, SettingsController settings) {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.l10n.readingTheme,
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: Spacing.md),
                ...AppThemeMode.values.map((mode) {
                  final l10n = context.l10n;
                  final label = switch (mode) {
                    AppThemeMode.light => l10n.themeLight,
                    AppThemeMode.blackWhite => l10n.themeBlackWhite,
                    AppThemeMode.dark => l10n.themeDark,
                    AppThemeMode.sepia => l10n.themeSepia,
                    AppThemeMode.trueBlack => l10n.themeTrueBlack,
                  };
                  final selected = settings.appThemeMode == mode;
                  return ListTile(
                    title: Text(label),
                    selected: selected,
                    trailing: selected
                        ? Icon(Icons.check,
                            color: Theme.of(context).colorScheme.primary)
                        : null,
                    onTap: () {
                      unawaited(settings.setAppThemeMode(mode));
                      Navigator.pop(context);
                    },
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showBookMenu(BuildContext context, Book book) {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: Text(context.l10n.removeFromLibrary),
                onTap: () {
                  context.read<BookRepository>().removeBook(book.id);
                  Navigator.pop(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(book.path,
                    style: Theme.of(context).textTheme.bodyMedium),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onImport});
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.menu_book_outlined,
                size: 96, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: Spacing.lg),
            Text(l10n.libraryEmptyTitle,
                style: Theme.of(context).textTheme.headlineMedium,
                textAlign: TextAlign.center),
            const SizedBox(height: Spacing.sm),
            Text(
              l10n.libraryEmptyBody,
              style: Theme.of(context).textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Spacing.lg),
            FilledButton.icon(
              onPressed: onImport,
              icon: const Icon(Icons.add),
              label: Text(l10n.importDocument),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContinueReadingCard extends StatelessWidget {
  const _ContinueReadingCard({required this.book, required this.onTap});
  final Book book;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.primaryContainer,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Spacing.md),
          child: Row(
            children: [
              Icon(Icons.play_circle_filled,
                  size: 48, color: scheme.onPrimaryContainer),
              const SizedBox(width: Spacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.l10n.continueReading,
                        style: Theme.of(context)
                            .textTheme
                            .labelLarge
                            ?.copyWith(color: scheme.onPrimaryContainer)),
                    const SizedBox(height: Spacing.xs),
                    Text(
                      book.title,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(color: scheme.onPrimaryContainer),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: Spacing.sm),
                    LinearProgressIndicator(
                      value: book.progress,
                      backgroundColor:
                          scheme.onPrimaryContainer.withOpacity(0.2),
                      color: scheme.onPrimaryContainer,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard(
      {required this.book, required this.onTap, required this.onLongPress});
  final Book book;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Container(
                color: scheme.surfaceContainerHighest,
                child:
                    book.coverPath != null && File(book.coverPath!).existsSync()
                        ? Image.file(File(book.coverPath!), fit: BoxFit.cover)
                        : Center(
                            child: Icon(_formatIcon(book.format),
                                size: 56, color: scheme.primary),
                          ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(Spacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    book.title,
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: Spacing.xs),
                  LinearProgressIndicator(value: book.progress),
                  const SizedBox(height: Spacing.xs),
                  Text(
                    '${(book.progress * 100).round()}%',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

IconData _formatIcon(BookFormat format) {
  switch (format) {
    case BookFormat.pdf:
      return Icons.picture_as_pdf_outlined;
    case BookFormat.epub:
      return Icons.menu_book_outlined;
    case BookFormat.txt:
      return Icons.notes_outlined;
    case BookFormat.html:
      return Icons.language_outlined;
    case BookFormat.docx:
      return Icons.description_outlined;
    case BookFormat.mobi:
      return Icons.book_outlined;
  }
}
