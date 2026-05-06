#!/usr/bin/env bash
# Symlink ts-switch into a directory on $PATH.
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)/ts-switch"
[ -x "$SRC" ] || { chmod +x "$SRC" 2>/dev/null || true; }
[ -x "$SRC" ] || { echo "error: $SRC is not executable" >&2; exit 1; }

# Prefer user-writable dirs already on PATH; fall back to /usr/local/bin (sudo).
candidates=("$HOME/.local/bin" "/opt/homebrew/bin" "/usr/local/bin")
DEST=""
for d in "${candidates[@]}"; do
  case ":$PATH:" in *":$d:"*)
    if [ -d "$d" ] && [ -w "$d" ]; then DEST="$d/ts-switch"; break; fi
  esac
done

if [ -z "$DEST" ]; then
  DEST="/usr/local/bin/ts-switch"
  echo "no user-writable bin dir on PATH; will use sudo for $DEST"
  sudo ln -sfn "$SRC" "$DEST"
else
  ln -sfn "$SRC" "$DEST"
fi

echo "✓ linked: $DEST → $SRC"
echo "  try: ts-switch list"
