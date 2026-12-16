#!/bin/bash
# Uploads Gala's static website (site/) and generated compat.json to Cloudflare R2 (gala.feng7.cn).
# Required env: R2_ENDPOINT, R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY
# Optional env: R2_BUCKET (defaults to gala-downloads)
set -euo pipefail
cd "$(dirname "$0")/.."

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

python3 - docs/compatibility.md "$STAGE/compat.json" <<'PY'
import json, re, sys

src, dst = sys.argv[1], sys.argv[2]
rows = []
with open(src, encoding="utf-8") as f:
    for line in f:
        line = line.strip()
        if not line.startswith("|") or line.startswith("| 游戏") or line.startswith("| ---"):
            continue
        parts = [p.strip() for p in line.strip("|").split("|")]
        if len(parts) < 2:
            continue
        game, profile = parts[0], parts[1]
        # Strip trailing `（\`profile-id\`）` so visitors see a clean Chinese profile label.
        profile = re.sub(r"（`[^`]+`）$", "", profile).strip()
        rows.append({"game": game, "profile": profile})

with open(dst, "w", encoding="utf-8") as f:
    json.dump(rows, f, ensure_ascii=False, indent=2)
PY

scripts/r2-upload.sh site/index.html "index.html" "no-cache" "text/html; charset=utf-8"
scripts/r2-upload.sh "$STAGE/compat.json" "compat.json" "public, max-age=300" "application/json; charset=utf-8"
scripts/r2-upload.sh site/assets/icon.png "assets/icon.png" "public, max-age=604800" "image/png"

for img in site/assets/*.webp; do
  [ -f "$img" ] || continue
  base=$(basename "$img")
  scripts/r2-upload.sh "$img" "assets/$base" "public, max-age=604800" "image/webp"
done

echo "Site uploaded to R2."
