#!/bin/bash
# Exits 0 only when How it works shows a diagram of Google's model sorting photos.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PY'
import pathlib
text = pathlib.Path("README.md").read_text()
start = text.lower().find("## how it works")
if start < 0:
    raise SystemExit("How it works section is missing")
end = text.lower().find("\n## ", start + 4)
section = text[start:end if end != -1 else None]
fence = chr(96) * 3 + "mermaid"
if fence not in section or "Google" not in section or "EmbeddingGemma" not in section:
    raise SystemExit("How it works is missing the Google model diagram")
PY
