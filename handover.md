# ReadsnView — Handover (continue here)

Snapshot at commit `ca05438` + uncommitted work (HEAD availability check,
Directionality fix). Use this file to resume in a fresh tab/session.

## Project
Native Android reading app (Flutter) that reads PDF/EPUB/TXT/HTML/DOCX/MOBI
aloud **with word-by-word highlighting**. Sideloaded APK, offline-first with
optional Google Cloud TTS (BYOK).

- Repo: `github.com/Leadexll/Readsnview.git` (**PRIVATE**), branch `main`
- App id: `com.readsnview.app`, minSdk 26, compileSdk 37
- Locales: English (`lib/l10n/app_en.arb`) + Tamil (`app_ta.arb`)
- **No local Flutter toolchain** (aarch64 PRoot) → **CI is the only verifier**:
  `flutter analyze --no-fatal-infos --no-fatal-warnings` → `flutter test` →
  `flutter build apk --release` (universal). Analyze fails fast (~2 min).

## Where things stand
- All recent pushes verified green. Last commit: `ca05438` (hide Tamil voice +
  null-safe download). Newer uncommitted: HEAD availability check + error
  overlay Directionality fix (`ae19596` pushed as of this write; verify).
- Device (Vivo) now runs builds fine: **loading screen → library → reader →
  cloud playback works**. Non-PDF formats render; errors surface on-screen.
- Fixed over the session: black screen/ANR via loading screen + per-step
  timeouts; Stack/Directionality root crash; neural worker native crash
  (switched to sherpa-onnx **pre-converted** Piper models); playback stutter
  (chunked queue + wait-for-real-completion); word-tap jump; voice download
  ANR (background-isolate extraction); debug log + exit reasons.

## Voice architecture (current)
- **Google Cloud TTS (any language)** — BYOK key, real `GET /v1/voices` list,
  searchable language dropdown + voices grouped by quality, play-sample button,
  `X-Android-Package` header, Test-key auto-saves. **Works on device.**
- **Offline neural (English only today)** — **sherpa-onnx pre-converted Piper
  tar.bz2**, downloaded on first use into `support/tts_models/<id>/`:
  - `en-us-ryan` → `vits-piper-en_US-ryan-medium-int8.tar.bz2` (~22 MB), espeak `en-us`, sid 6
  - `en-gb-northern-male` → `vits-piper-en_GB-northern_english_male-medium.tar.bz2` (~58 MB), espeak `en-gb-x-rp`, sid 9
  - `ta-in-rasa` **HIDDEN** — converted package exists only on a private GitHub
    Release (`tts-voices`), which returns 404 to the unauthenticated app. Do not
    re-add until the asset URL returns 200.
- **System voices** — `TtsCatalogService`/`flutter_tts` fallback.

## Key files
- `lib/services/neural_voice_manifest.dart` — `NeuralVoiceSpec` catalog
  (`vits-piper-*` tar.bz2 URLs + size). Currently en-us-ryan + en-gb-northern-male.
- `lib/services/neural_voice_store.dart` — download: streams to temp file,
  **extracts in `Isolate.run`** (no ANR), `Content-Length` progress, single
  download guard `_downloading`, HEAD availability cache
  (`getVoiceAvailable`/`checkVoiceAvailable`/`refreshAvailable`).
- `lib/services/neural_tts_engine.dart` — sherpa_onnx VITS worker isolate,
  per-voice engines keyed by voice id, sync file logging before every native
  call (so a native crash shows the last step), `_playAndWait` for real
  `ProcessingState.completed`.
- `lib/services/tts_service.dart` — router `play()` → cloud/neural/system;
  chunked queue `_buildChunks` (sentence-boundary 200–400 chars), neural
  prefetch, `_playLock` debounce, `jumpToWord` restart, per-chunk logging
  (text length / synth ms / duration / gap).
- `lib/ui/voices/unified_voice_sheet.dart` — cloud search + offline tiles
  (Download only when HEAD ok) + system.
- `lib/ui/reader/reader_screen.dart` — PDF/text/TXT reader; safe-reader switch;
  tap→jump. `rich_document_view.dart` + `plain_text_reader.dart` (safe, default.
  `rich_document_view` blank was fixed by calling `_ensureRecognizers()`).
- `lib/ui/errors/error_overlay.dart` — global error handler (`runZonedGuarded`,
  `FlutterError.onError`, `PlatformDispatcher.onError`), non-blocking banner,
  Copy button, writes to debug log. **Above `MaterialApp`, needs
  `Directionality(ltr)` + `ScaffoldMessenger.maybeOf`.**
- `lib/core/debug_log.dart` — file-backed logger, 12-frame stack truncation.
- `lib/services/exit_reasons.dart` + `android/.../MainActivity.kt` — reads
  `ActivityManager.getHistoricalProcessExitReasons` at startup into the log.
- `lib/ui/settings/debug_log_screen.dart` — Debug Log screen (Copy All / Last 50 /
  Clear), reachable from library app bar (bug icon) and Settings.
- `.github/workflows/build.yml` — free disk, generate keystore deterministically
  (`keytool` fixed params → same signature every run, so updates install over
  each other), universal build, artifact `readsnview-release-apk`.
- `.github/workflows/convert_tamil_voice.yml` — workflow_dispatch: converts a
  raw Piper model via `tool/convert_piper_voice.py` (adds sherpa metadata,
  generates tokens.txt, tar.bz2), publishes to Release `tts-voices`. Asset is
  **not downloadable by the app while the repo is private**.

## Immediate TODO (see future plan.md)
1. Uncommitted work `ae19596` — make sure CI green.
2. Decide the public hosting for the Tamil voice asset, or keep it hidden
   ("coming soon" + Cloud Tamil note already in UI).
3. Optional: make `flutter pub get && flutter analyze` feasible locally, else
   rely on CI analyze for fast feedback.

## Build/CI
- Push with GitHub PAT:
  `git push https://x-access-token:<PAT>@github.com/Leadexll/Readsnview.git main`.
  **The user shared a PAT in chat twice — tell them to rotate it.**