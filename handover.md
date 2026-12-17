# ReadsnView — Handover (continue here)

Snapshosed at commit `4cbb905` (Voice repair + searchable Google Cloud voices).
Use this file to resume work in a fresh tab/session.

## Project
Native Android reading app (Flutter) that reads PDF/EPUB/TXT/HTML/DOCX/MOBI
aloud **with word-by-word highlighting**. Sideloaded APK, offline-first but with
optional Google Cloud TTS (BYOK).

- Repo: `github.com/Leadexll/Readsnview.git` (private), branch `main`
- App id: `com.readsnview.app`, minSdk 26, compileSdk 37
- Locales: English (`lib/l10n/app_en.arb`) + Tamil (`app_ta.arb`)
- **No local Flutter toolchain** (aarch64 PRoot) → **CI is the only verifier**.
  `flutter analyze --no-fatal-infos --no-fatal-warnings` then `flutter test`
  then `flutter build apk --release --target-platform android-arm64`.

## Where things stand
- Last green build: `2a54b90` (arm64 APK, 211 MB, voices bundled).
- Current `main` = `4cbb905` (just pushed, **CI in progress**). It fixes the
  broken voice sheet + adds searchable Google Cloud voices + real cloud playback.
  **Verify CI is green before continuing Phase C.**

## Voice architecture (intended end state)
Three sources per language, **exactly one active**:
1. **Google Cloud TTS (any language)** — BYOK API key, real `GET /v1/voices`
   list (all ~380 voices / ~57 languages), searchable language dropdown +
   searchable voices, type labels (Chirp3-HD / WaveNet / Neural2 / Studio /
   Standard / Custom), cached. Free tier ≈ 1M Neural2 chars/month.
2. **Offline neural (English + Tamil only)** — Kokoro (Michael US sid 6,
   George UK sid 9, ONE model download) + Piper Tamil (Rasa sid 0). **Planned:
   download on first use, NOT bundled** (APK should shrink to ~60–90 MB).
3. **System voices** — existing `TtsCatalogService`/`flutter_tts` fallback.

User decisions (locked):
- Offline voices **download on first use**; clearly say English + Tamil can be
  downloaded for offline reading; all other languages via Google Cloud free key.
- English + Tamil ALSO available from the Google API key (cloud section covers
  them too).
- Universal APK preferred once models leave the build; keep system voices as a
  fallback option.
- Google voices must be searchable (done in `4cbb905`).
- ~200 MB total on-device download is fine.

## Files that matter
- `lib/ui/voices/unified_voice_sheet.dart` — voice picker (cloud search /
  offline / system). Just rewritten clean.
- `lib/services/tts_service.dart` — playback router: `play()` → cloud
  (`isCloudConfigured`) → neural (`isNeuralConfigured`) → system. Cloud now
  stores `_cloudLocale` and plays via injected `CloudTtsService`.
- `lib/services/cloud_tts_provider.dart` — `GoogleCloudTtsProvider`
  (`listVoices` fetches all + prefix filter; `synthesize`), `CloudVoice`,
  `CloudTtsException`.
- `lib/services/cloud_tts_service.dart` — provider registry + `listVoices`.
- `lib/services/cloud_voice_settings.dart` — secure API-key storage.
- `lib/services/settings_controller.dart` — per-language cloud voice
  (`{voice, locale}` JSON) + neural sid; `selectedCloudVoiceFor`,
  `cloudVoiceLocaleFor`, `isUsingCloudVoice`, `setCloudVoiceFor`, etc.
- `lib/services/neural_tts_engine.dart` — Kokoro/Piper via sherpa_onnx isolate;
  currently `_copyBundledModels` (assets) → **Phase C replaces with runtime
  download** (models at `support/tts_models/kokoro|ta/...`).
- `lib/services/neural_tts_engine.dart` pins model names; URLs/SHAs were in
  `tool/fetch_tts_models.sh` + `tool/piper_tokens.py` (deleted in `4cbb905`? —
  verify; SHAs: Kokoro archive
  `c9f0dd…`, model `e0530c…`, voices `a372c6…`, tokens `4f31c7…`; Tamil onnx
  `1befd7…`, json `e49a5f…`).
- `lib/ui/reader/reader_screen.dart` — `_detectAndApplyVoice` applies
  cloud→neural→system; `_pickVoice` always opens the unified sheet.
- `lib/services/tts_catalog_service.dart` / `tts_catalog.dart` — system voices.
- `lib/models/content_block.dart`, `lib/services/document_parser.dart`,
  `lib/services/{epub,docx,html,mobi,txt}_parser.dart`,
  `lib/services/document_tokenizer.dart` — multi-format reading (PDF via
  pdfrx in `reader_screen`; text formats via `RichDocumentView`).

## Remaining phases (see future plan.md)
- **C: offline download-on-first-use.** Remove bundled assets
  (`assets/tts/`, pubspec assets, CI fetch steps, `_copyBundledModels`); add a
  per-voice downloader (URL/SHA/size manifest, progress bar, SHA-256 verify,
  delete-to-free-space, Test voice). Clear copy: "Download neural AI voice for
  offline reading (N MB)". Google Cloud key still optional.
- **B (partially done):** voices.list is live + searchable in `4cbb905`;
  still to do: cache the list, error strings localized, quotas note.
- **D:** ensure reader apply/select stays single-source (mostly done in
  `4cbb905`); add settings "manage voice downloads / free space".
- **E:** l10n for new strings (search hints currently hardcoded English),
  NOTICE.txt updates, universal APK build, update docs.

## Build/CI
- `.github/workflows/build.yml` — free-disk step, then pub/gen-l10n/analyze/
  test/build arm64/upload. Artifact `readsnview-release-apk-arm64`.
- Push with the GitHub PAT (`workflow` scope) via
  `git push https://x-access-token:<PAT>@github.com/Leadexll/Readsnview.git main`.
  **The user already shared one PAT in chat — tell them to rotate it.**