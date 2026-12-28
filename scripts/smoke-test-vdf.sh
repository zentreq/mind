#!/usr/bin/env bash
# Run only on a temporary synthetic fixture; never touch the user's media.
set -euo pipefail
app="${1:-dist/MIND.app}"
source="$app/Contents/Resources/VDF-engine"
test -x "$source/vdf-cli"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
/usr/bin/ditto "$source" "$work/engine"
mkdir "$work/media" "$work/db"
ffmpeg -hide_banner -loglevel error -f lavfi -i "testsrc2=size=320x240:rate=24" -t 20 -an -c:v libx264 -pix_fmt yuv420p "$work/media/a.mp4"
cp "$work/media/a.mp4" "$work/media/b.mp4"
"$work/engine/vdf-cli" scan-and-compare --include "$work/media" --db "$work/db" --combined-matching --percent 96 --parallelism 1 --format json --output "$work/results.json"
python3 - "$work/results.json" <<'PY'
import json, sys
from pathlib import Path
report = json.loads(Path(sys.argv[1]).read_text())
assert isinstance(report, list), "Expected upstream group array"
assert any({Path(item["Path"]).name for item in group["Items"]} >= {"a.mp4", "b.mp4"} for group in report), report
print("Bundled VDF detected the synthetic duplicate pair.")
PY
