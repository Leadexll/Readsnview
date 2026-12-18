# ReadsnView — Future Plan

Resume after `ca05438` / `ae19596` (voice hardening + new offline voice loop).

## 1. Tamil offline voice — publish a reachable asset (biggest item)
Goal: add `ta-in-rasa` (rasa female, AI4Bharat, CC-BY-4.0) as a third offline
voice, downloadable by the app.

- Conversion already works: `tool/convert_piper_voice.py`
  (downloads `tinisoft/piper-ta_IN-rasa_female-medium`, adds sherpa metadata
  `model_type=vits, comment=piper, voice=ta, sample_rate=22050`,
  `n_speakers=1`, generates `tokens.txt` from `phoneme_id_map` [157 tokens],
  packs `model.onnx` + `tokens.txt` → tar.bz2).
- `convert_tamil_voice.yml` publishes it to GitHub Release `tts-voices`
  (59,927,064 B). **Blocked:** repo is private → anonymous HTTP = 404.
- Path to unblock:
  1. Host the tar.bz2 somewhere the app can HEAD/GET anonymously
     (HuggingFace public repo, or make the GitHub repo/release public).
  2. `curl -I <url>` → confirm **200**.
  3. Re-add to `neural_voice_manifest.dart` with size from `Content-Length`;
     restore `tts_service.dart` sid 0 ↔ voice, `configureNeural('ta')`,
     `isNeuralConfigured` includes 'ta', `reader_screen._isNeuralLanguage('ta')`,
     and the test expectation (3 voices).
  4. The existing HEAD-availability check will then show Download.
  5. Test phrase: "வணக்கம், இது ஒரு சோதனை." — log sample rate + audio duration.

## 2. Phase B+ — Cloud voices polish
- Cache `voices.list` in prefs (~24 h).
- Localize every hardcoded UI string → `app_en.arb` / `app_ta.arb`.
- Quota/usage note; keep the per-voice play-sample button.

## 3. Phase D — selection consistency & management
- Verify `TtsService.play()` routing is single-source per language.
- Settings "Manage voice downloads" (list / size / delete).
- Optional active-source badge in the reader app bar.

## 4. Phase E — copy / docs / release
- l10n sweep.
- `assets/notices/NOTICE.txt`: runtime downloads (Piper CC-BY-4.0 incl.
  AI4Bharat Rasa, piper_phonemize/eSpeak GPL-3.0, sherpa-onnx Apache-2.0,
  system TTS providers).
- Tag a release; consider moving signing keystore to a repo secret.
- **Rotate the GitHub PAT** shared in chat.

## Nice-to-have later
- More offline languages (manifest is per-voice).
- OCR for scanned PDFs (broken Tamil text detection exists in
  `tamil_text_diagnostics.dart`; OCR mode planned but not built).
- EPUB/DOCX inline images rendering (block model has ImageBlock; renderer is
  text-only today).