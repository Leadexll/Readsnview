# ReadsnView — Plan

Detailed work order. Status as of `4cbb905` (Phase A complete, CI green).

## Phase A — Voice repair ✅ DONE (`4cbb905`)
- Rewrote `unified_voice_sheet.dart` clean: Google Cloud voices (searchable
  language dropdown + searchable voice list, type/gender labels), offline
  (en/ta) section, system section; single active source per language.
- `TtsService`: injected `CloudTtsService`, `updateCloudApiKey()`,
  `listCloudVoices()`, `_cloudLocale`; `_playCloud` now uses the live service
  (cloud actually plays, all languages).
- `CloudTtsService`/provider: `listVoices` fetches all + prefix filter; removed
  invalid self-export.
- `SettingsController`: cloud voice = `{voice, locale}` per language.
- Reader applies cloud → neural → system on open; `_pickVoice` always opens the
  unified sheet.

## Phase B — Cloud voices polish (in progress)
- [x] Real `GET /v1/voices` list + searchable UI (done in Phase A).
- [ ] Cache the voices list (prefs, ~24 h) so the sheet opens instantly.
- [ ] Localize new strings (search hints are hardcoded English) → ARB en + ta.
- [ ] "Test voice" button per cloud voice (short `synthesize` sample).
- [ ] Quota/usage note in the cloud section.

## Phase C — Offline voices: download on first use (NEXT)
Remove bundled ~200 MB; download English + Tamil neural models at runtime.
- [ ] `lib/services/neural_voice_manifest.dart`: per-voice
  `{id, language, files:[{url, sha256, size}]}`.
  - English K/kokoro: `model.int8.onnx` (134 MB) + `voices.bin` + `tokens.txt`
    (downloaded once; Michael us sid 6, George uk sid 9 share it).
  - Tamil: `ta_IN-rasa_female-medium.onnx` (64 MB) + `tokens.txt`.
  - SHAs from the deleted `tool/fetch_tts_models.sh` (Kokoro model
    `e0530c…`, voices `a372c6…`, tokens `4f31c7…`; Tamil onnx `1befd7…`).
- [ ] `NeuralVoiceDownloadController`: notDownloaded → downloading(progress) →
  downloaded/failed; `.part` + SHA-256 verify + rename; delete().
- [ ] `NeuralTtsEngine`: drop `_copyBundledModels`; require files present.
- [ ] pubspec: remove `assets/tts/`; CI: remove fetch/cache-model steps.
- [ ] Sheet offline section: Download (progress) / Test / Use.
- [ ] Settings: "Voice downloads" (list + delete + size).
- [ ] CI back to universal `flutter build apk --release`.

## Phase D — Selection consistency
- [ ] Reader + playback stay single-source (offline only if downloaded).
- [ ] Active-source badge in reader app bar (nice-to-have).

## Phase E — Polish / release
- [ ] l10n sweep en + ta; `NOTICE.txt` (runtime downloads licensing).
- [ ] Universal APK, tag release. **Rotate the shared GitHub PAT.**

## Verification loop
No local Flutter → push and check CI
(`flutter analyze --no-fatal-infos --no-fatal-warnings` → `flutter test` →
`flutter build apk --release --target-platform android-arm64`).
Push via: `git push https://x-access-token:<PAT>@github.com/Leadexll/Readsnview.git main`.