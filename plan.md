# ReadsnView — Plan

Detailed work order. Status as of `ca05438` / `ae19596` (voice hardening + new
offline voice loop).

## Done & verified
- **Loading screen** — `runApp()` fires immediately; each init step
  (database/settings/cloud keys/audio/voice store/TTS engine/catalog) runs
  after first frame with 5s timeout + try/catch. No more black screens.
- **Global error capture** — `runZonedGuarded`, `FlutterError.onError`,
  `PlatformDispatcher.onError` → non-blocking banner + debug log + Copy.
- **Offline voices = sherpa-onnx pre-converted Piper tar.bz2** (was crashing
  raw Piper): en-us-ryan (sid 6), en-gb-northern-male (sid 9). Download-once,
  background-isolate extraction, HEAD availability check.
- **Playback queue** — sentence-boundary chunks (200–400 chars), neural
  prefetch, wait for real `just_audio` completion, debounce, jumpToWord restart.
- **Google Cloud voices** — real `GET /v1/voices`, search + quality grouping +
  sample button. Works on device.
- **Debug log + historical exit reasons** — Settings > Debug log, library app
  bar bug icon, 12-frame stacks.
- Non-PDF safe reader (`PlainTextReader`) + `RichDocumentView` `_ensureRecognizers()` fix.
- Deterministic CI signing keystore (fixes "app not installed" on update).

## Open work

### 0. Verify `ae19596` CI green
HEAD availability check + error overlay Directionality fix were just pushed.
`gh run list --limit 1` → confirm success before continuing.

### 1. Tamil offline voice (blocked on public asset)
- Converted `vits-piper-ta_IN-rasa_female-medium.tar.bz2` (~59 MB) was created
  by `convert_tamil_voice.yml` and published to Release `tts-voices`, but the
  repo is **private** → app HEAD/download returns **404** (GitHub hides private
  content). `ta-in-rasa` is currently REMOVED from the catalog; UI shows
  "coming soon, use Google Cloud Tamil".
- When to add back (`neural_voice_manifest.dart` + `tts_service.dart` sid 0 +
  `reader_screen` `_isNeuralLanguage('ta')` + test): only once the asset URL
  returns 200 to anonymous HEAD. Options: make repo public, or host the tar.bz2
  on HuggingFace/public URL and update `size` from `Content-Length`.

### 2. Phase B+ — Cloud polish
- [ ] Cache `voices.list` (prefs ~24 h) so the sheet opens instantly.
- [ ] Localize remaining hardcoded strings (search hints, "Checking…",
  "Not available", "Debug log", "Safe reader") → ARB en + ta.
- [ ] Quota/usage note in the cloud section.

### 3. Phase D — selection & management
- [ ] Settings "Manage voice downloads" (list, size, delete) — delete() exists
  in the store, UI not wired.
- [ ] Active-source badge in reader app bar (nice-to-have).

### 4. Phase E — polish / release
- [ ] l10n sweep en + ta.
- [ ] `assets/notices/NOTICE.txt`: runtime downloads (Piper CC-BY-4.0 incl.
  AI4Bharat Rasa, piper_phonemize/eSpeak GPL-3.0, sherpa-onnx Apache-2.0,
  system TTS).
- [ ] Universal APK already; tag a release.
- [ ] Replace the deterministic keystore with a committed fixed key stored in
  GitHub **secrets** if better control is desired. **Rotate the shared PAT.**

## Verification loop
No local Flutter → push and check CI
(`flutter analyze --no-fatal-infos --no-fatal-warnings` → `flutter test` →
`flutter build apk --release`). Analyze fails in ~2 min — use it before
spending time anywhere else. Push via:
`git push https://x-access-token:<PAT>@github.com/Leadexll/Readsnview.git main`.