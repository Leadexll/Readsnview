#!/usr/bin/env python3
"""Convert a raw Piper .onnx + .onnx.json to sherpa-onnx vits-piper format.

Usage:
  python3 tool/convert_piper_voice.py \
    --name rasa_female --kind medium --lang ta_IN \
    --url-model https://huggingface.co/tinisoft/piper-ta_IN-rasa_female-medium/resolve/main/ta_IN-rasa_female-medium.onnx \
    --url-json  https://huggingface.co/tinisoft/piper-ta_IN-rasa_female-medium/resolve/main/ta_IN-rasa_female-medium.onnx.json \
    --output vits-piper-ta_IN-rasa_female-medium.tar.bz2
"""
import argparse
import json
import os
import sys
import tarfile
import urllib.request
from typing import Any, Dict

HAS_ONNX = False
try:
    import onnx

    HAS_ONNX = True
except ImportError:
    pass


def download(url: str, dest: str) -> None:
    print(f"Downloading {url} -> {dest}")
    urllib.request.urlretrieve(url, dest)
    size = os.path.getsize(dest)
    print(f"  {size} bytes")


def load_config(filename: str) -> Dict[str, Any]:
    with open(filename, "r", encoding="utf-8") as f:
        return json.load(f)


def generate_tokens(config: Dict[str, Any], out: str) -> None:
    id_map = config["phoneme_id_map"]
    with open(out, "w", encoding="utf-8") as f:
        for s, i in sorted(id_map.items(), key=lambda x: (x[1] if isinstance(x[1], int) else x[1][0])):
            if s == "\n":
                continue
            if len(s) > 1:
                continue
            idx = i if isinstance(i, int) else i[0]
            f.write(f"{s} {idx}\n")
    lines = open(out).readlines()
    print(f"Generated tokens.txt: {len(lines)} entries")
    print(f"  First: {lines[0].strip()}")
    print(f"  Last:  {lines[-1].strip()}")


def add_metadata(filename: str, meta: Dict[str, Any]) -> None:
    if not HAS_ONNX:
        print("onnx package not available — skipping metadata injection")
        return
    model = onnx.load(filename)
    while len(model.metadata_props):
        model.metadata_props.pop()
    for key, value in meta.items():
        prop = model.metadata_props.add()
        prop.key = key
        prop.value = str(value)
    onnx.save(model, filename)
    print(f"Added metadata to {filename}: {json.dumps(meta)}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--name", required=True)
    parser.add_argument("--kind", required=True)
    parser.add_argument("--lang", required=True)
    parser.add_argument("--url-model", required=True)
    parser.add_argument("--url-json", required=True)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()

    onnx_file = f"{args.lang}-{args.name}-{args.kind}.onnx"
    json_file = f"{args.lang}-{args.name}-{args.kind}.onnx.json"

    download(args.url_model, onnx_file)
    download(args.url_json, json_file)

    config = load_config(json_file)
    espeak_voice = config["espeak"]["voice"]
    sample_rate = config["audio"]["sample_rate"]
    num_speakers = config.get("num_speakers", 1)
    lang_code = config.get("language", {}).get("code", args.lang)

    print(f"Config: espeak_voice={espeak_voice} sample_rate={sample_rate} "
          f"num_speakers={num_speakers} lang_code={lang_code}")

    generate_tokens(config, "tokens.txt")

    meta = {
        "model_type": "vits",
        "comment": "piper",
        "language": args.lang.replace("_", " ").title(),
        "voice": espeak_voice,
        "version": 1,
        "has_espeak": 1,
        "has_g2pw": 0,
        "n_speakers": num_speakers,
        "sample_rate": sample_rate,
    }
    add_metadata(onnx_file, meta)

    # Package as vits-piper tar.bz2 (model.onnx + tokens.txt only)
    with tarfile.open(args.output, "w:bz2") as tar:
        tar.add(onnx_file, arcname="model.onnx")
        tar.add("tokens.txt", arcname="tokens.txt")

    out_size = os.path.getsize(args.output)
    print(f"\nCreated {args.output}: {out_size} bytes")

    # Cleanup
    for f in [onnx_file, json_file, "tokens.txt"]:
        if os.path.exists(f):
            os.remove(f)

    # Return the file size for CI
    print(f"SIZE={out_size}")


if __name__ == "__main__":
    main()
