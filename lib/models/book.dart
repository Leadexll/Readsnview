class Book {
  const Book({
    required this.id,
    required this.title,
    required this.path,
    this.coverPath,
    this.lastWordIndex = 0,
    this.totalWords = 0,
    this.lastOpenedAt,
  });

  final String id;
  final String title;
  final String path;
  final String? coverPath;
  final int lastWordIndex;
  final int totalWords;
  final DateTime? lastOpenedAt;

  double get progress =>
      totalWords <= 0 ? 0 : (lastWordIndex / totalWords).clamp(0.0, 1.0);

  bool get hasProgress => lastWordIndex > 0;

  Book copyWith({
    String? title,
    String? coverPath,
    int? lastWordIndex,
    int? totalWords,
    DateTime? lastOpenedAt,
  }) {
    return Book(
      id: id,
      title: title ?? this.title,
      path: path,
      coverPath: coverPath ?? this.coverPath,
      lastWordIndex: lastWordIndex ?? this.lastWordIndex,
      totalWords: totalWords ?? this.totalWords,
      lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'path': path,
        'cover_path': coverPath,
        'last_word_index': lastWordIndex,
        'total_words': totalWords,
        'last_opened_at': lastOpenedAt?.millisecondsSinceEpoch,
      };

  static Book fromMap(Map<String, Object?> map) {
    return Book(
      id: map['id'] as String,
      title: map['title'] as String,
      path: map['path'] as String,
      coverPath: map['cover_path'] as String?,
      lastWordIndex: (map['last_word_index'] as int?) ?? 0,
      totalWords: (map['total_words'] as int?) ?? 0,
      lastOpenedAt: map['last_opened_at'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(map['last_opened_at'] as int),
    );
  }
}
