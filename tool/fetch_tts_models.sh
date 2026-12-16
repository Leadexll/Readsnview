#!/usr/bin/env bash
# Downloads the bundled offline voices into assets/tts/ before a build.
#
# The model weights are large (~200 MB) and are intentionally NOT committed to
# git. CI runs this script before `flutter build`; contributors can run it
# manually for local builds. Everything is pinned by SHA-256 so a changed
# upstream file fails loudly instead of shipping silently.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$ROOT/assets/tts"
KOKORO_DIR="$DEST/kokoro"
TA_DIR="$DEST/ta"

# --- Kokoro 82M int8 English (2 male + 8 female voices), Apache-2.0 ----------
KOKORO_URL="https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-int8-en-v0_19.tar.bz2"
KOKORO_ARCHIVE_SHA="c9f0dd393615805b0bab050c340834d5e684e732aec91c0e860cd30e982c08bd"
KOKORO_MODEL_SHA="e0530c5031c03c5dc957edfc6d72582c2246e9b4566643ff67eeb03610c11641"
KOKORO_VOICES_SHA="a372c67b056ef0b695c375d39b99630d23fb07ad4c8d87aa32a19a62fca523ad"
KOKORO_TOKENS_SHA="4f31c71282d14af4e926cd12462078fe9d20d00c589e63fe2750a8f56d6d7f7b"

# --- Piper Tamil (single expressive female speaker), CC-BY-4.0 --------------
TA_MODEL="ta_IN-rasa_female-medium.onnx"
TA_URL="https://huggingface.co/tinisoft/piper-ta_IN-rasa_female-medium/resolve/main/${TA_MODEL}"
TA_SHA="1befd7c4034429cecf3143d5eab4810b29833420aedb951bef4092779d074d59"
TA_JSON_URL="${TA_URL}.json"
TA_JSON_SHA="e49a5f947bfe64bc232d9f900a163b3b771b812780fd8efe0d411a3d8f4b4ee2"

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

# Returns success when $1 exists and matches $2.
matches() {
  [[ -f "$1" ]] && [[ "$(sha256 "$1")" == "$2" ]]
}

download() {
  echo "  downloading $(basename "$2")..."
  curl -fL --retry 3 --retry-delay 5 --connect-timeout 30 -o "$2" "$1"
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$KOKORO_DIR" "$TA_DIR"

if matches "$KOKORO_DIR/model.int8.onnx" "$KOKORO_MODEL_SHA" \
  && matches "$KOKORO_DIR/voices.bin" "$KOKORO_VOICES_SHA" \
  && matches "$KOKORO_DIR/tokens.txt" "$KOKORO_TOKENS_SHA"; then
  echo "Kokoro English voice already present, skipping."
else
  echo "Fetching Kokoro English voice..."
  download "$KOKORO_URL" "$TMP/kokoro.tar.bz2"
  if [[ "$(sha256 "$TMP/kokoro.tar.bz2")" != "$KOKORO_ARCHIVE_SHA" ]]; then
    echo "Kokoro archive checksum mismatch" >&2
    exit 1
  fi
  tar -xjf "$TMP/kokoro.tar.bz2" -C "$TMP"
  SRC="$(dirname "$(find "$TMP" -name model.int8.onnx -type f | head -n 1)")"
  cp "$SRC/model.int8.onnx" "$SRC/voices.bin" "$SRC/tokens.txt" "$KOKORO_DIR/"
  cp "$SRC/LICENSE" "$KOKORO_DIR/LICENSE"
  matches "$KOKORO_DIR/model.int8.onnx" "$KOKORO_MODEL_SHA" || { echo "Kokoro model checksum mismatch" >&2; exit 1; }
  matches "$KOKORO_DIR/voices.bin" "$KOKORO_VOICES_SHA" || { echo "Kokoro voices checksum mismatch" >&2; exit 1; }
  matches "$KOKORO_DIR/tokens.txt" "$KOKORO_TOKENS_SHA" || { echo "Kokoro tokens checksum mismatch" >&2; exit 1; }
fi

if matches "$TA_DIR/$TA_MODEL" "$TA_SHA" && matches "$TA_DIR/$TA_MODEL.json" "$TA_JSON_SHA"; then
  echo "Tamil voice already present, skipping."
else
  echo "Fetching Tamil voice..."
  download "$TA_URL" "$TMP/$TA_MODEL"
  download "$TA_JSON_URL" "$TMP/$TA_MODEL.json"
  if [[ "$(sha256 "$TMP/$TA_MODEL")" != "$TA_SHA" ]]; then
    echo "Tamil model checksum mismatch" >&2
    exit 1
  fi
  if [[ "$(sha256 "$TMP/$TA_MODEL.json")" != "$TA_JSON_SHA" ]]; then
    echo "Tamil config checksum mismatch" >&2
    exit 1
  fi
  cp "$TMP/$TA_MODEL" "$TMP/$TA_MODEL.json" "$TA_DIR/"
fi

# Piper models do not ship a sherpa-onnx tokens.txt; derive it from the model's
# phoneme_id_map (the ids are already contiguous 0..N-1).
python3 "$ROOT/tool/piper_tokens.py" "$TA_DIR/$TA_MODEL.json" "$TA_DIR/tokens.txt"

echo "Offline voices ready in $DEST"
du -sh "$KOKORO_DIR" "$TA_DIR"
