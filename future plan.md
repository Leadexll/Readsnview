# ReadsnView — Future Plan

Resume after `4cbb905` (voice repair + searchable Google Cloud voices).

## 0. Verify `4cbb905` CI
Confirm Analyze + Test + Build (arm64) are green before Phase C. If not, read
`gh run view <id> --log-failed`, fix, re-push.

## 1. Phase C — Offline voices: download on first use (biggest remaining item)

Goal: English + Tamil neural voices are **not bundled**; they download on first
use. APK shrinks ~211 MB → ~60–90 MB; move CI back to universal APK.

- [ ] `NeuralVoiceManifest` (new `lib/services/neural_voice_manifest.dart`):
  per voice: `{id, language, storageDir, files:[{url, sha256, size}]}`.
  - English (Kokoro): `model.int8.onnx` (134 MB) + `voices.bin` +
    `tokens.txt`. Prefer individual-file URLs (e.g. HuggingFace
    `csukuangfj/kokoro-int8-en-v0_19/...`); fallback to the existing
    `.tar.bz2` decoded with `archive` tar/bzip2 (already a dep).
  - Tamil (Piper): `ta_IN-rasa_female-medium.onnx` (64 MB) + generated
    `tokens.txt` (reuse `tool/piper_tokens.py` logic — run it at download time
    or ship a precomputed tokens file; the model .onnx.json has phoneme_id_map).
  - Reuse SHAs from the (now deleted) `tool/fetch_tts_models.sh`.
- [ ] `NeuralVoiceDownloadController` (ChangeNotifier): states
  `notDownloaded → downloading(bytes,total) → downloaded / failed(error)`;
  stream responses to `.part` files, verify SHA-256, atomic rename; `delete()`
  to free space; store state in prefs. Expose per voice.
- [ ] `NeuralTtsEngine`: remove `_copyBundledModels` (rootBundle). `_prepare`
  should require the chosen model's files present (support/tts_models/...) and
  pass paths to the worker as today. Gate `_playNeural` on downloaded model.
- [ ] pubspec: remove `assets/tts/...`; keep `assets/notices/`.
- [ ] CI (`build.yml`): remove "Fetch bundled voice weights" + "Cache bundled
  voice weights" steps; change build to universal
  `flutter build apk --release` (or keep arm64 if disk complains); artifact name
  back to `readsnview-release-apk`.
- [ ] Delete `tool/fetch_tts_models.sh`, `tool/piper_tokens.py` (or keep tokens
  generator only for CI/dev of tokens file).
- [ ] Sheet UI (unified_voice_sheet offline section): per voice show
  Download (with progress) / Test / Use. Copy:
  "English & Tamil can be downloaded once for fully offline reading."
- [ ] Settings: "Voice downloads" row listing downloaded models + delete +
  size + free-space.

## 2. Phase B+ — Cloud voices polish
- Cache the `voices.list` result (prefs, e.g. 24 h) so the sheet opens fast.
- Localize new strings (search hints / "Search languages…" are hardcoded
  English now): add ARB keys en + ta, run gen-l10n.
- Show quota/usage note, and a "Test voice" button on each cloud voice
  (reuse `synthesize` on a short sentence) so users don't burn quota
  experimenting.

## 3. Phase D — selection consistency & management
- Reader already applies cloud→neural→system in `_detectAndApplyVoice`.
  Verify `TtsService.play()` routing stays single-source after Phase C
  (offline only if downloaded).
- Consider showing the active source badge in the reader app bar.

## 4. Phase E — copy / docs / release
- l10n sweep (en + ta) for all new strings.
- `assets/notices/NOTICE.txt`: update to describe runtime downloads (Kokoro
  Apache-2.0, Piper CC-BY-4.0, piper_phonemize/eSpeak GPL-3.0, sherpa-onnx
  Apache-2.0).
- Universal APK in CI; tag a release.
- **Rotate the GitHub PAT** shared in chat.

## Nice-to-have later
- More offline languages (manifest is per-voice; add one line per voice).
- OCR for scanned PDFs (out of scope).
- EPUB/DOCX inline images rendering (block model has ImageBlock; renderer is
  text-only today).