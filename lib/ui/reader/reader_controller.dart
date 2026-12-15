import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../models/book.dart';
import '../../models/word_token.dart';

/// Holds the loaded document's word index and current reading position.
class ReaderController extends ChangeNotifier {
  ReaderController({required this.book});

  final Book book;

  PdfDocument? _document;
  PdfDocument? get document => _document;

  List<WordToken> _words = const [];
  List<WordToken> get words => _words;

  Map<int, List<WordToken>> _wordsByPage = const {};
  Map<int, List<WordToken>> get wordsByPage => _wordsByPage;

  int _currentWordIndex = 0;
  int get currentWordIndex => _currentWordIndex;

  int _currentPage = 1;
  int get currentPage => _currentPage;

  WordToken? get currentWord =>
      (_currentWordIndex >= 0 && _currentWordIndex < _words.length)
          ? _words[_currentWordIndex]
          : null;

  void setDocument(PdfDocument document) {
    _document = document;
  }

  void setWords(List<WordToken> words, Map<int, List<WordToken>> byPage) {
    _words = words;
    _wordsByPage = byPage;
    notifyListeners();
  }

  void setCurrentWordIndex(int index, {bool notify = true}) {
    final clamped = words.isEmpty ? 0 : index.clamp(0, words.length - 1);
    if (_currentWordIndex == clamped && !notify) return;
    _currentWordIndex = clamped;
    final w = currentWord;
    if (w != null) _currentPage = w.pageNumber;
    if (notify) notifyListeners();
  }

  void setCurrentPage(int page) {
    _currentPage = page;
  }
}
