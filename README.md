# ReadsnView

ReadsnView is a native Android reading app (Flutter, Material 3) that reads documents aloud while highlighting the **exact word** being spoken on top of the **original document layout** (images, fonts, and page design stay intact).

> Stage 1: PDF reading with original-layout highlighting + Android system TTS + background playback.

## Features (Stage 1)

- **Original-layout PDF viewer** (pdfrx) — pages render as they are designed.
- **Word-by-word highlighting** drawn over the real page using PDF text-layer bounding boxes (current word + soft sentence highlight).
- **Tap a word** to start reading from there. Pinch/zoom/scroll supported; highlights stay aligned. Auto-scroll keeps the current word visible, with a "jump to current" button.
- **Android system TTS** (`flutter_tts`) driving highlights via word progress callbacks; falls back to timer-based highlighting if word events are unavailable.
- **Playback controls**: play/pause, stop, previous/next sentence, speed 0.5x–2.0x, voice picker.
- **Background playback** with a foreground media notification, lock-screen controls, Bluetooth buttons, and audio focus (screen off supported).
- **Library**: local database (title, cover placeholder, progress, last word index), book grid, "Continue reading" card, import via file picker, and "Open with / Share to" for PDFs.
- **Themes**: Light, Dark, Sepia, True Black.
- **Clear message** for scanned PDFs with no selectable text layer ("OCR comes in stage 3").

## Project structure

```
lib/
  core/theme/        Material 3 theme + spacing + theme modes
  models/            Book and shared WordToken model (index, text, sentence, page bounds)
  data/              sqflite book repository
  services/          PDF word extraction, TTS, audio_service handler
  ui/library/        Library screen (grid, continue card, import/share-in)
  ui/reader/         Reader (pdfrx overlay highlights) + controls
android/             Android host, permissions, media service/receiver
.github/workflows/   CI build
```

## Shared word model

Every document becomes an ordered list of `WordToken`s: `index`, `text`, `sentenceIndex`, `pageNumber`, and `bounds` (on the original page). Speech and highlighting both run from this list so later engines (e.g. Kokoro) and formats can plug in without changing the reader.

## Build locally

Prerequisites: Flutter (stable), Android SDK, Java 17.

```bash
cd readaloud
flutter pub get
flutter analyze
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

## Download the APK from GitHub Actions

1. Open the repository on GitHub and go to the **Actions** tab.
2. Open the latest **Build Android APK** workflow run (triggered on every push).
3. In the **Artifacts** section, download **`readsnview-release-apk`**.
4. Unzip it and install `app-release.apk` on your Android device (enable "Install unknown apps" if prompted).

## Notes / roadmap

- Stage 1 supports **PDFs with a selectable text layer**. Scanned/image-only PDFs show a clear "OCR comes in stage 3" message.
- Stage 2: richer library/reading features and more formats.
- Stage 3: OCR for scanned documents and pluggable higher-quality TTS engines.
