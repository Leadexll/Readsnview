import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/book.dart';
import '../models/book_format.dart';

class BookRepository extends ChangeNotifier {
  Database? _db;
  final List<Book> _books = [];
  final _uuid = const Uuid();

  List<Book> get books => List.unmodifiable(_books);

  Book? get continueReading {
    final withProgress = _books.where((b) => b.hasProgress).toList();
    if (withProgress.isEmpty) return null;
    withProgress.sort((a, b) {
      final at = a.lastOpenedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bt = b.lastOpenedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bt.compareTo(at);
    });
    return withProgress.first;
  }

  Future<void> init() async {
    final dir = await getApplicationDocumentsDirectory();
    final dbPath = p.join(dir.path, 'readsnview.db');
    _db = await openDatabase(
      dbPath,
      version: 3,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE books(
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            path TEXT NOT NULL,
            cover_path TEXT,
            format TEXT NOT NULL DEFAULT 'pdf',
            blocks_json TEXT,
            last_word_index INTEGER NOT NULL DEFAULT 0,
            total_words INTEGER NOT NULL DEFAULT 0,
            last_opened_at INTEGER
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            "ALTER TABLE books ADD COLUMN format TEXT NOT NULL DEFAULT 'pdf'",
          );
        }
        if (oldVersion < 3) {
          await db.execute(
            "ALTER TABLE books ADD COLUMN blocks_json TEXT",
          );
        }
      },
    );
    await _load();
  }

  Future<void> _load() async {
    final rows = await _db!.query('books', orderBy: 'last_opened_at DESC');
    _books
      ..clear()
      ..addAll(rows.map(Book.fromMap));
    notifyListeners();
  }

  Future<Book> addBook(String path) async {
    // Avoid duplicates by path.
    final existing = _books.where((b) => b.path == path).toList();
    if (existing.isNotEmpty) {
      final book = existing.first.copyWith(lastOpenedAt: DateTime.now());
      await updateBook(book);
      return book;
    }
    final name = p.basenameWithoutExtension(path);
    final book = Book(
      id: _uuid.v4(),
      title: name.isEmpty ? 'Untitled' : name,
      path: path,
      format: bookFormatFromPath(path) ?? BookFormat.pdf,
      lastOpenedAt: DateTime.now(),
    );
    await _db!.insert('books', book.toMap());
    _books.insert(0, book);
    notifyListeners();
    return book;
  }

  Future<void> updateBook(Book book) async {
    await _db!
        .update('books', book.toMap(), where: 'id = ?', whereArgs: [book.id]);
    final idx = _books.indexWhere((b) => b.id == book.id);
    if (idx >= 0) {
      _books[idx] = book;
    } else {
      _books.insert(0, book);
    }
    notifyListeners();
  }

  Future<void> updateProgress(String bookId,
      {required int lastWordIndex, int? totalWords}) async {
    final idx = _books.indexWhere((b) => b.id == bookId);
    if (idx < 0) return;
    final updated = _books[idx].copyWith(
      lastWordIndex: lastWordIndex,
      totalWords: totalWords ?? _books[idx].totalWords,
      lastOpenedAt: DateTime.now(),
    );
    await updateBook(updated);
  }

  Future<void> removeBook(String bookId) async {
    await _db!.delete('books', where: 'id = ?', whereArgs: [bookId]);
    _books.removeWhere((b) => b.id == bookId);
    notifyListeners();
  }

  Future<void> markOpened(String bookId) async {
    final idx = _books.indexWhere((b) => b.id == bookId);
    if (idx < 0) return;
    await updateBook(_books[idx].copyWith(lastOpenedAt: DateTime.now()));
  }

  /// Returns false when the file no longer exists on disk.
  bool fileExists(Book book) => File(book.path).existsSync();
}
