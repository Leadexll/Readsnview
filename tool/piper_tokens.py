#!/usr/bin/env python3
"""Generate a sherpa-onnx tokens.txt from a Piper .onnx.json phoneme_id_map."""

import json
import sys
from pathlib import Path


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: piper_tokens.py <model.onnx.json> <tokens.txt>", file=sys.stderr)
        return 2

    config = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    phoneme_id_map = config["phoneme_id_map"]

    rows = []
    for token, ids in phoneme_id_map.items():
        if not ids:
            continue
        rows.append((int(ids[0]), token))
    rows.sort()

    ids = [token_id for token_id, _ in rows]
    if ids != list(range(len(ids))):
        raise SystemExit(f"phoneme ids are not contiguous from 0: {ids}")

    out = Path(sys.argv[2])
    with out.open("w", encoding="utf-8") as fh:
        for token_id, token in rows:
            fh.write(f"{token} {token_id}\n")

    print(f"wrote {out} ({len(rows)} tokens)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
