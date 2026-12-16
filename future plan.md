# ReadsnView — Future Plan

What's next after `91187bf` (offline neural voices, PDF UX, B&W theme, MOBI)
and the uncommitted multi-format change. See `handover.md` for current state.

## 1. Ship + validate (immediate)

1. Commit + push `main` (includes `91187bf` and the multi-format change) →
   CI builds → download `readsnview-release-apk` artifact.
2. Device test checklist:
   - First-run: voice-copy progress, time taken, memory behavior.
   - Kokoro `am_michael` (US) and `bm_george` (UK) quality + switching.
   - Tamil voice quality (Rasa female) — judge whether to swap models.
   - PDF: free scroll + pinch zoom, auto-follow, Current button, tap-to-seek,
     2 s hold ring.
   - **New formats**: import + read an EPUB, TXT, HTML, DOCX and MOBI; check
     highlight, tap-to-seek, auto-follow, resume position, and that old PDF
     library entries still open (DB v1→v2 migration).
   - Background playback: lock screen, Bluetooth, notification controls.
   - `blackWhite` and `trueBlack` themes.
3. Fix whatever CI or the device uncovers (remember: no local toolchain —
   iterate through CI).

## 2. More formats — DONE (uncommitted change set)

EPUB, TXT, HTML, DOCX and MOBI are implemented: `BookFormat` + DB v2
migration, `TextDocumentService`/`TextWordService`, the flow-style
`TextReaderView`, import/share/manifest wiring, and
`test/text_document_service_test.dart`. See `handover.md` for the file map.
Remaining polish (optional): extract EPUB cover art into `Book.coverPath`,
and a per-format font-size control in the text reader.

## 3. Voice quality follow-ups (optional)

- Tamil alternatives, one-line swaps in `tool/fetch_tts_models.sh`:
  - `ta_IN-ValluvarNeural-medium` (Apache-2.0, 60.6 MB) if Rasa female
    disappoints.
  - `sivasub987/paradee-tamil-tts` (Kokoro-82M-Tamil distilled, 8.5 MB,
    Apache-2.0) — smallest, but needs a second runtime + Tamil G2P.
- English: more Kokoro speakers are available (sids 5/10 are other males) if
  wanted.
- Attribution screen showing `assets/notices/NOTICE.txt` in settings.

## 4. Optional: BYOK cloud "Ultra" (deferred, default off)

- User-supplied API key (store in `flutter_secure_storage`, never in repo).
- Cloud TTS with word timings if the provider supplies them; fall back to the
  offline engine when no key is set.

## 5. Distribution polish

- Release signing (currently debug-keyed CI builds); versionCode bumping.
- Play Store path (if ever): 200 MB weights exceed direct upload — use Play
  Asset Delivery / expansion files, or split APKs (models downloaded on first
  run instead of bundled). GPL-3.0 obligations for piper_phonemize/eSpeak-NG
  need review before commercial distribution.
- Optional big-ticket item: OCR for scanned PDFs (ML Kit / Tesseract) so they
  can highlight + seek too.

## Housekeeping

- `lib/ui/theme/` and `lib/ui/widgets/` are empty dirs — fill or remove.
- Keep dependency versions pinned exactly (project rule).
- Keep `compileSdk 37`, Gradle/AGP versions, Java 17 as-is.
- Consider tagging releases (`v1.0.0+1`, …) once stable.
