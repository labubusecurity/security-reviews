#!/usr/bin/env bash
# static-sweep.sh — mechanical first pass for the review lanes.
#
# Usage: static-sweep.sh <repo-dir> [source-subdir]
# Example: static-sweep.sh ~/repos/3rd/fbonsai src
#
# Read-only: greps only, executes nothing from the target tree.
# Every hit needs a human verdict in a lane report; a clean sweep
# is not a pass on its own.
set -u
REPO=${1:?usage: static-sweep.sh <repo-dir> [source-subdir]}
SRC=${2:-.}

echo "== dangerous primitives (whole repo) =="
grep -rnE 'shell[[:space:]]*=[[:space:]]*True|os\.system|os\.popen|eval\(|exec\(|__import__|pickle|ctypes|runpy|marshal\.loads' "$REPO" --exclude-dir=.git || echo "  (none)"

echo "== process launches in source =="
grep -rnE 'subprocess|Popen|os\.exec|pty\.fork' "$REPO/$SRC" || echo "  (none)"

echo "== network primitives in source =="
grep -rnE 'socket|urllib|requests|http\.client|https?://' "$REPO/$SRC" || echo "  (none)"

echo "== filesystem mutation in source =="
grep -rnE 'os\.(remove|unlink|rename|mkdir|rmdir|chmod)|\.write\(' "$REPO/$SRC" || echo "  (none)"
grep -rnE "open\([^)]*['\"][[:space:]]*[wa]" "$REPO/$SRC" || echo "  (no write-mode opens)"

echo "== encoded payloads / suspicious unicode (whole repo) =="
grep -rnE 'base64|b64decode|codecs\.decode' "$REPO" --exclude-dir=.git || echo "  (none)"
grep -rlP '[\x{200b}-\x{200f}\x{202a}-\x{202e}\x{feff}]' "$REPO" --exclude-dir=.git || echo "  (no zero-width/bidi characters)"

echo "== build surface =="
ls "$REPO"/setup.py "$REPO"/setup.cfg 2>/dev/null || echo "  (no setup.py/setup.cfg)"
grep -nE 'dependencies|requires-python|build-backend' "$REPO/pyproject.toml" 2>/dev/null || true

echo "== git hooks (want: only *.sample) =="
ls "$REPO/.git/hooks/" 2>/dev/null | grep -v '\.sample$' || echo "  (only samples)"
