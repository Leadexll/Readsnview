/// Supported document formats and helpers to map a file path to one.
///
/// Kept free of Flutter imports so it can be unit-tested and used from
/// services without pulling in the widget layer.
library;

enum BookFormat { pdf, epub, txt, html, docx, mobi }

/// File extensions accepted by the importer, in the order shown to users.
const List<String> kSupportedImportExtensions = <String>[
  'pdf',
  'epub',
  'txt',
  'text',
  'html',
  'htm',
  'docx',
  'mobi',
  'prc',
];

extension BookFormatX on BookFormat {
  /// Stable identifier persisted in the database.
  String get id => name;

  bool get isPdf => this == BookFormat.pdf;

  /// Human-readable format name (not localized).
  String get label => switch (this) {
        BookFormat.pdf => 'PDF',
        BookFormat.epub => 'EPUB',
        BookFormat.txt => 'Text',
        BookFormat.html => 'HTML',
        BookFormat.docx => 'Word',
        BookFormat.mobi => 'MOBI',
      };
}

/// Returns the [BookFormat] for [path] based on its extension, or `null` when
/// the extension is not supported.
BookFormat? bookFormatFromPath(String path) {
  final cleaned = path.split('#').first.split('?').first;
  final dot = cleaned.lastIndexOf('.');
  if (dot < 0 || dot == cleaned.length - 1) return null;
  final ext = cleaned.substring(dot + 1).toLowerCase();
  switch (ext) {
    case 'pdf':
      return BookFormat.pdf;
    case 'epub':
      return BookFormat.epub;
    case 'txt':
    case 'text':
      return BookFormat.txt;
    case 'html':
    case 'htm':
      return BookFormat.html;
    case 'docx':
      return BookFormat.docx;
    case 'mobi':
    case 'prc':
      return BookFormat.mobi;
    default:
      return null;
  }
}

/// Parses a persisted [id] back into a [BookFormat], defaulting to PDF for
/// unknown or missing values (pre-migration rows).
BookFormat bookFormatFromId(String? id) {
  for (final format in BookFormat.values) {
    if (format.id == id) return format;
  }
  return BookFormat.pdf;
}
