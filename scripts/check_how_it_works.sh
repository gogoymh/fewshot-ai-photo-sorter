#!/bin/bash
# Exits 0 only when How it works shows a diagram of Google's model sorting photos.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PY'
import pathlib
root = pathlib.Path(".")
text = root.joinpath("README.md").read_text()
start = text.lower().find("## how it works")
if start < 0:
    raise SystemExit("How it works section is missing")
end = text.lower().find("\n## ", start + 4)
section = text[start:end if end != -1 else None]
needed = ("Google", "EmbeddingGemma", "docs/how-it-works.png", "docs/how-it-works-dark.png")
missing = [item for item in needed if item not in section]
if missing:
    raise SystemExit("How it works is missing the Google model diagram: " + ", ".join(missing))
for name in ("docs/how-it-works.html", "docs/how-it-works.png", "docs/how-it-works-dark.png"):
    if not root.joinpath(name).is_file():
        raise SystemExit("missing " + name)
PY
