#!/usr/bin/env bash
# Launch Neon Brass at the main menu. Re-imports first when the project is new or any script
# changed since the last import (keeps Godot's class cache current).
#   scripts/play.sh                 # main menu
#   scripts/play.sh --play          # straight into a quick battle (you vs scripted Suits)
#   scripts/play.sh --spectate      # bot vs bot, auto-follow camera (C toggles)
# Env: GODOT (default "godot", Godot 4.7).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-godot}"
command -v "$GODOT" >/dev/null || { echo "play: godot not found (install Godot 4.7 or set GODOT=...)" >&2; exit 1; }
CACHE="$ROOT/game/.godot/global_script_class_cache.cfg"
if [ ! -f "$CACHE" ] || [ -n "$(find "$ROOT/game" -path "$ROOT/game/.godot" -prune -o \( -name '*.gd' -o -name '*.json' -o -name '*.png' \) -newer "$CACHE" -print -quit)" ]; then
	echo "play: importing project (first run or files changed)..." >&2
	"$GODOT" --headless --path "$ROOT/game" --import >/dev/null 2>&1 || true
	[ -f "$CACHE" ] && touch "$CACHE"
fi
exec "$GODOT" --path "$ROOT/game" -- "$@"
