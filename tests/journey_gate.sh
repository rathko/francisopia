#!/usr/bin/env bash
# Rendered finger/mouse journey, then a fresh process against the same isolated save.
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
if [[ "${1:-}" == "--display" ]]; then export DISPLAY="$2"; fi
: "${DISPLAY:?Set DISPLAY or pass --display}"
RUN_DIR="$(mktemp -d "${TMPDIR:-/tmp}/francisopia-journey.XXXXXX")"
export XDG_CACHE_HOME="$RUN_DIR/cache"
export LIBGL_ALWAYS_SOFTWARE=1
export __GLX_VENDOR_LIBRARY_NAME=mesa
export __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json
for mode in tap_navigation_playthrough portal_tap_playthrough portal_priority_playthrough letter_choice_playthrough shop_playthrough axe_playthrough way_down_playthrough friend_playthrough hut_climb_playthrough weather_playthrough cave_tiles_playthrough about_build_stamp_playthrough beacon_interact_playthrough friend_bubble_playthrough home_castle_playthrough menu_scroll_playthrough house_targets_playthrough level_resume_playthrough happy_path_playthrough happy_path_resume; do
    export XDG_DATA_HOME="$RUN_DIR/journey/data"
    if [[ "$mode" != happy_path* ]]; then export XDG_DATA_HOME="$RUN_DIR/$mode/data"; fi
    export FRANCISOPIA_SHOTS="$RUN_DIR/$mode/screenshots"
    mkdir -p "$XDG_DATA_HOME" "$FRANCISOPIA_SHOTS"
    timeout 240s godot --audio-driver Dummy --path "$PROJECT_DIR" --script "tests/$mode.gd" > "$RUN_DIR/$mode.log" 2>&1 || { cat "$RUN_DIR/$mode.log"; exit 1; }
    cat "$RUN_DIR/$mode.log"
    if rg -q 'SCRIPT ERROR|^ERROR:|^FAIL:|Lambda capture|ObjectDB instances leaked' "$RUN_DIR/$mode.log" || ! rg -q 'PLAYTHROUGH: 0 failures' "$RUN_DIR/$mode.log"; then exit 1; fi
done
echo "PASS: journey gate. Evidence: $RUN_DIR"
