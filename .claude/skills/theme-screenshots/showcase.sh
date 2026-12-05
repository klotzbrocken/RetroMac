#!/bin/bash
# One showcase shot per theme: main menu open + Read Me + My Computer (Windows) / File Manager (3.1) / TextEdit (others).
# Derived from .claude/skills/theme-screenshots/shoot.sh; same capture (only RetroMac, desktop, menu bar, TextEdit).
set -u
SK="$(cd "$(dirname "$0")" && pwd)"
OUT="$1"; shift
APP="/Applications/RetroMac Dev.app"; DOMAIN=com.retromac.app.dev
THEMES_DIR="$(cd "$SK/../../.." && pwd)/Resources/Themes"
BIN="${TMPDIR:-/tmp}/retromac-capture"
[ "$BIN" -nt "$SK/capture.swift" ] || swiftc -O "$SK/capture.swift" -o "$BIN" 2>/dev/null || { echo "capture did not compile"; exit 1; }
front() { osascript -e 'tell application "System Events" to get name of first process whose frontmost is true' 2>/dev/null; }
quit_app() {
  osascript -e 'quit app "RetroMac Dev"' >/dev/null 2>&1; sleep 4
  # A copy that did not quit (a modal alert holds it) would stack under the next theme's shot.
  pgrep -f "RetroMac Dev.app/Contents/MacOS/RetroMac$" >/dev/null && { echo "RetroMac Dev did not quit, stopping"; exit 1; }
  return 0
}
manifest() { grep -l "\"id\": \"$1\"" "$THEMES_DIR"/*/theme.json 2>/dev/null | head -1; }
OLD_THEME=$(defaults read $DOMAIN dockTheme 2>/dev/null); OLD_BOOT=$(defaults read $DOMAIN bootPhaseMode 2>/dev/null)
TEXTEDIT_RAN=$(pgrep -xq TextEdit && echo 1 || echo 0)
restore() {
  quit_app
  [ -n "$OLD_THEME" ] && defaults write $DOMAIN dockTheme "$OLD_THEME"
  if [ -n "$OLD_BOOT" ]; then defaults write $DOMAIN bootPhaseMode "$OLD_BOOT"; else defaults delete $DOMAIN bootPhaseMode 2>/dev/null; fi
  [ "$TEXTEDIT_RAN" = 0 ] && osascript -e 'quit app "TextEdit" saving no' >/dev/null 2>&1
}
trap restore EXIT
defaults write $DOMAIN bootPhaseMode desktop
finder_front() {
  [ "$(front)" = Finder ] && return 0
  osascript -e 'tell application "Finder" to activate' >/dev/null 2>&1; sleep 1
  [ "$(front)" = Finder ] && return 0
  echo "$NAME: waiting for the Finder in front (Cmd-Tab to the Finder)..."
  for i in $(seq 300); do [ "$(front)" = Finder ] && { sleep 1; return 0; }; sleep 1; done
  return 1
}
for T in "$@"; do
  M=$(manifest "$T"); [ -z "$M" ] && { echo "$T: no such theme"; continue; }
  NAME=$(basename "$(dirname "$M")" .retromactheme)
  MACBAR=$(grep -q '"hideMenuBarDefault": true' "$M" && echo 0 || echo 1)
  if grep -q '"finder": "winfile"' "$M"; then
    # Windows 3.1: Program Manager is always there; File Manager bottom-left so its title stays in view.
    EXTRA=""; ENVS=(RETROMAC_ONLY_APPS=none RETROMAC_OPEN_EXPLORER= RETROMAC_EXPLORER_AT=40,470 RETROMAC_OPEN_README=1 RETROMAC_README_RIGHT=1); DOC=""
  elif grep -q '"finder": "explorer"' "$M"; then
    EXTRA=""; ENVS=(RETROMAC_ONLY_APPS=none RETROMAC_OPEN_EXPLORER= RETROMAC_OPEN_README=1 RETROMAC_README_RIGHT=1 RETROMAC_OPEN_START_MENU=1); DOC=""
  elif grep -q '"style": "gem"' "$M"; then
    # Atari: the APPS window is the titled window; placed left so the Read Me stays in view.
    EXTRA=""; ENVS=(RETROMAC_ONLY_APPS=none RETROMAC_OPEN_README=1 RETROMAC_README_RIGHT=1 RETROMAC_OPEN_START_MENU=1); DOC=""
    GEM_OLD=$(defaults read $DOMAIN "NSWindow Frame GEMAppsWindow" 2>/dev/null)
    defaults write $DOMAIN "NSWindow Frame GEMAppsWindow" "175 230 580 560 0 0 1470 923"
  else
    EXTRA=com.apple.TextEdit; ENVS=(RETROMAC_ONLY_APPS=com.apple.TextEdit RETROMAC_OPEN_README=1 RETROMAC_README_RIGHT=1 RETROMAC_OPEN_START_MENU=1)
    DOC=$(osascript -e 'tell application "TextEdit" to return name of (make new document)' 2>/dev/null)
    osascript -e 'tell application "System Events" to set visible of process "TextEdit" to true' \
              -e "tell application \"TextEdit\" to set bounds of (first window whose name is \"$DOC\") to {${TE_BOUNDS:-110, 370, 660, 790}}" >/dev/null 2>&1
  fi
  for try in 1 2 3; do
    quit_app
    defaults write $DOMAIN dockTheme "$T"
    env RETROMAC_AUTOACTIVATE_THEME=1 RETROMAC_QA_DELAY=6 "${ENVS[@]}" nohup "$APP/Contents/MacOS/RetroMac" >/dev/null 2>&1 &
    sleep 4
    if [ "$MACBAR" = 1 ]; then finder_front || { echo "$NAME: no Finder, skipped"; break; }; fi
    sleep 9
    if [ "$MACBAR" = 0 ] || [ "$(front)" = Finder ]; then "$BIN" "$OUT/$NAME.png" $EXTRA && echo "$NAME.png"; break; fi
    echo "$NAME: Finder lost the front, once more"
  done
  if [ -n "${GEM_OLD+x}" ]; then
    quit_app
    if [ -n "$GEM_OLD" ]; then defaults write $DOMAIN "NSWindow Frame GEMAppsWindow" "$GEM_OLD"; else defaults delete $DOMAIN "NSWindow Frame GEMAppsWindow" 2>/dev/null; fi
    unset GEM_OLD
  fi
  [ -n "$DOC" ] && osascript -e "tell application \"TextEdit\" to close document \"$DOC\" saving no" >/dev/null 2>&1 || true
done
