# ReadsnView — Handover

Snapshot of project state. See `future plan.md` for what's next.

## Project

ReadsnView — native Android reading app (Flutter) that reads documents aloud
with word-by-word highlighting. Sideloaded APK, offline-first.

- Repo: `github.com/Leadexll/Readsnview.git` (private), branch `main`
- App id / package: `com.readsnview.app`, label "ReadsnView", minSdk 26, compileSdk 37
- Locales: English (`lib/l10n/app_en.arb`) + Tamil (`app_ta.arb`)

## Current state (important)

- `main` is at `91187bf` and is **1 commit ahead of origin/main — NOT pushed**.
- On top of that there is a new **uncommitted** change set adding
  multi-format support (EPUB/TXT/HTML/DOCX/MOBI import + a flow-style text
  reader). See "Multi-format support (uncommitted)" below.
- Last pushed commit: `6c0a58a` (CI run `49715985762` green: pub get,
  gen-l10n, analyze, test, `flutter build apk`, artifact `readsnview-release-apk`).
- **Next step: commit + push `91187bf` and the formats change, let CI build,
  download the artifact, device-test.**
- There is **no Flutter toolchain on this machine** (aarch64 PRoot environment),
  so CI is the only compile/analyze/test verification. Code must be written
  extra carefully; mistakes surface only in CI.

## Multi-format support (uncommitted)

Adds EPUB, TXT, HTML, DOCX and MOBI alongside PDF.

- `lib/models/book_format.dart` — `BookFormat` enum, `bookFormatFromPath`,
  `kSupportedImportExtensions`. `Book` gains a `format` field (defaults to
  PDF); DB bumped to **v2** with an `ALTER TABLE books ADD COLUMN format`
  migration in `BookRepository`.
- `lib/services/text_document_service.dart` — `TextDocumentService.extract`
  turns TXT/HTML/DOCX/EPUB/MOBI into paragraphs (zip via `archive`, XML via
  `xml`, HTML via `html`; MOBI reuses `mobi_text_service`). `TextWordService
  .tokenize` splits paragraphs into `WordToken`s (sentence indexing mirrors
  the PDF service, incl. Tamil danda `।`).
- `lib/ui/reader/text_reader_view.dart` — flow-style reader: sentence list with
  per-word tap-to-seek, sentence + word highlight, estimated-offset auto-follow
  refined with `Scrollable.ensureVisible`, user-scroll turns follow off.
- `reader_screen.dart` branches on `book.format.isPdf`: PDF keeps pdfrx; text
  formats use `TextReaderView`. Shared TTS wiring extracted into `_wireTts`.
- `library_screen.dart` imports all supported extensions (file picker + share
  intent), per-format icons, updated copy.
- `AndroidManifest.xml` VIEW/SEND intent-filters for epub/txt/html/docx/mobi.
- l10n: `unsupportedFileFormat`, `importDocument`, `errorReadingDocument`;
  removed `onlyPdfSupported`/`importPdf`; welcome/banner copy de-PDFied.
- Tests: `test/text_document_service_test.dart` (tokenizer + TXT/HTML/DOCX/EPUB
  extraction + error paths).

## Commit history (newest first)

| Commit | What |
|---|---|
| `91187bf` | Offline neural voices, PDF free-scroll/seek UX, B&W theme, MOBI parser (19 files, +1508/−134) |
| `6c0a58a` | Rename to ReadsnView, persist theme, pin dependencies |
| `7d27301` | Generate localizations and run tests in CI |
| `92a548c` | Fix analyzer errors in language detection |
| `8d07fd7` | Phase 1 voice management and localization |
| `5dbf2db` | Keep PDF page still and fix word highlight offset |
| `3231ab7` | Register compileSdk override before evaluation |
| `7adb2dc` | Force plugin compileSdk 37 |

## What shipped in `91187bf`

### 1. Offline neural voices (the headline feature)

- Stack: `sherpa_onnx 2.0.4` (Apache-2.0) + `piper_phonemize 1.6.1` (GPL-3.0)
  + `just_audio 0.10.6`.
- **English**: Kokoro-82M int8 — `am_michael` (US male, sid 6) and `bm_george`
  (UK male, sid 9). Phonemized with piper_phonemize `voice: 'en-us'`.
- **Tamil**: Piper `ta_IN-rasa_female-medium` (CC-BY-4.0), espeak voice `ta`.
  sherpa-onnx needs a `tokens.txt`, which Piper doesn't ship — generated from
  the model's `phoneme_id_map` by `tool/piper_tokens.py` (157 tokens, ids
  0–156, contiguous — asserted in the script).
- Weights (~200 MB total) are **fetched in CI** by `tool/fetch_tts_models.sh`
  (pinned URLs + SHA-256 for every file), bundled as Flutter assets under
  `assets/tts/` (gitignored), then copied to the app-support directory on
  first run via `rootBundle` (`.part` temp + rename, marker file `tts-v1`).
- Inference runs in a **dedicated isolate** (`_neuralWorkerMain` in
  `lib/services/neural_tts_engine.dart`) so the UI thread never blocks. Each
  sentence is synthesized to a temp WAV (sherpa `writeWave`) and played with
  `just_audio`; the worker replies with path + duration.
- Word highlighting during a sentence is **estimated** from character weights
  and the real clip duration (models expose no timestamps) — sentence-accurate,
  word-approximate.
- Playback flows through the existing `audio_service` media session, so
  lock-screen controls / Bluetooth keep working. `flutter_tts` remains the
  fallback for every other language.
- Voice choice is persisted per language (`neural_sid_en` / `neural_sid_ta` in
  `SettingsController`); `lib/ui/voices/neural_voice_sheet.dart` is the picker;
  system voices are still selectable.

### 2. PDF reader UX (`lib/ui/reader/`)

- Continuous **free scroll + pinch zoom** (was: fixed fit-page).
- **Auto-follow**: the dictating page is scrolled into view while reading;
  dragging turns follow off; the **Current** button (appbar) jumps back to the
  current word's page and re-enables follow.
- **Tap a word** = seek + play. **Hold ~2 s (ring indicator)** = seek + play.
- Tap empty margin toggles the controls bar.

### 3. Theme

- New `blackWhite` high-contrast mode (pure white + pure black).
- `trueBlack` reworked to pure black/white. Persisted via `theme_mode`.

### 4. MOBI

- Best-effort PalmDOC text extractor (`lib/services/mobi_text_service.dart`,
  LZ77 + CP-1252) with tests. Not yet wired into the library import UI.

## Build & run

- CI: `.github/workflows/build.yml` — caches `assets/tts`, runs
  `tool/fetch_tts_models.sh`, then `flutter pub get` / `gen-l10n` / `analyze` /
  `test` / `flutter build apk --release`; uploads artifact
  `readsnview-release-apk`.
- APK size after models: **~240–270 MB**. Fine for sideloading; too large for
  direct Play upload (would need Play Asset Delivery).
- `environment.sdk: ">=3.14.0 <4.0.0"` (pdfrx 3.7.0 requires it). All
  dependency versions are **pinned exactly** — keep it that way.
- Local dev: run `bash tool/fetch_tts_models.sh` once before a local build.

## Locked decisions

- Formats: PDF + EPUB + TXT + HTML + DOCX + MOBI — **all wired** (see
  "Multi-format support (uncommitted)"). Deps pinned: `archive 4.7.1`,
  `xml 7.2.0`, `html 0.15.8`.
- English: 2 male voices (US + UK) — done. Tamil: 1 voice (Rasa female) —
  done; alternative swap: `ta_IN-ValluvarNeural-medium` (Apache-2.0).
- Offline-only voices; BYOK cloud "Ultra" deferred, default off.
- PDF is view-only; the original file is never modified; extracted words live
  in memory/cache only.
- **Do not use `epubx`** (archive 3 / image 3 conflict with `pdfrx_engine`'s
  archive 4 / image 4).

## Known limitations / risks

- Word timing is estimated (see above); expect small drift on long sentences.
- Scanned PDFs (no text layer) cannot highlight or seek without OCR — a banner
  is shown instead. OCR is out of scope for now.
- First run copies ~200 MB; possible ~130 MB heap spike on low-RAM devices;
  the worker isolate adds native memory on top.
- `just_audio` + `audio_service` background behavior and the 2 s hold gesture
  have **not been validated on a real device**.
- `piper_phonemize` / eSpeak-NG data are GPL-3.0 — fine for personal
  sideloading; review obligations before any commercial redistribution
  (see `assets/notices/NOTICE.txt`).
- Tamil voice quality is unverified until a device test.

## Tests

- `test/language_detector_test.dart`, `test/word_token_test.dart`,
  `test/mobi_text_service_test.dart`, `test/text_document_service_test.dart`.
  CI runs `flutter test`.
- No local build possible — expect to iterate via CI.

## Pointers

- Neural engine: `lib/services/neural_tts_engine.dart`
- TTS orchestration (neural + system fallback): `lib/services/tts_service.dart`
- Reader: `lib/ui/reader/reader_screen.dart` (+ `reader_controller.dart`,
  `reader_controls.dart`, `text_reader_view.dart`)
- Text extraction / tokenizing: `lib/services/text_document_service.dart`,
  `lib/models/book_format.dart`
- Voice pickers: `lib/ui/voices/neural_voice_sheet.dart`, `voice_picker_sheet.dart`
- Model fetching / token generation: `tool/fetch_tts_models.sh`, `tool/piper_tokens.py`
- Research artifacts (not in repo): `/tmp/opencode` — pdfrx 3.7.0 source,
  Kokoro archive, sherpa_onnx/piper_phonemize/just_audio/archive/xml/html
  package sources.
