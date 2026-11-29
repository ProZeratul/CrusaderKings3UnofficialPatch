#!/usr/bin/env bash
# Drive a running CK3 window: screenshots, clicks, keys, console commands, run files, logs.
# Backends: macOS (screencapture, cliclick, osascript) and Linux X11 (xdotool, ImageMagick, xclick.py).
# Coordinates for `click` are pixels in the 1400px-wide screenshot produced by `shot`.
set -euo pipefail
# TODO: macOS is untested since the sandbox hardening; test and tune it before using.

# The checkout this script is in
ROOT=$(cd "$(dirname "$0")/../../.." && pwd -P)
set -a; . "$ROOT/.env"; set +a
BIN="$CK3_BASE_DIR/../binaries"
# Not under $TMPDIR: this script runs outside the sandbox, so its files must live where the sandbox
# can read but not write, or a planted symlink would redirect its writes.
SHOTS=$HOME/.cache/ck3-shots
SMALL=1400   # width of the downscaled screenshot that click coordinates refer to
MAXLINE=255  # console input limit; longer input overflows into game hotkeys
DEBUG_LOG="$CK3_USER_DIR/logs/debug.log"
SAVES="$CK3_USER_DIR/save games"
MOD="$CK3_USER_DIR/mod/CrusaderKings3UnofficialPatch.mod"
MOD_ORIG="$CK3_USER_DIR/mod/.CrusaderKings3UnofficialPatch.mod.orig"  # saved by launch --mod
PIDFILE="$CK3_USER_DIR/.claude-ck3.pid"  # the game started by launch; exit kills only this one
OS=$(uname)

die() { echo "ck3.sh: $*" >&2; exit 2; }

# Only accept paths in this checkout or under /tmp, resolved without symlinks, and in plain characters.
safe_path() {
  local p=$1
  [[ "$p" =~ ^[[:alnum:]_./\ -]+$ ]] || die "unsupported characters in path: $p"
  case "$p" in "$ROOT"/*|/tmp/*) ;; *) die "path outside $ROOT and /tmp: $p" ;; esac
}

# Numbers only: bash arithmetic evaluates a value like a[$(cmd)], which would run cmd.
# No leading zeros, which arithmetic reads as octal.
num() { local v; for v in "$@"; do [[ "$v" =~ ^(0|[1-9][0-9]{0,4})$ ]] || die "not a number: $v"; done; }

# Claude Code's sandbox makes the CK3 user dir read-only and hides the display, so fail early with a hint.
[ -w "$CK3_USER_DIR" ] || die "can't write $CK3_USER_DIR, probably running inside the Claude Code sandbox; use '$0 <command>', with nothing else in the Bash call."

mkdir -p -m 700 "$SHOTS"

# --- platform primitives ---------------------------------------------------

if [ "$OS" = Darwin ]; then
  activate() { open -a "$BIN/ck3.app"; sleep 1; }
  # window origin and size in points, title bar included (matches screencapture -R)
  geometry() {
    osascript -e 'tell application "System Events" to tell (first process whose name is "ck3") to get {position, size} of window 1' | tr -d ' ' | tr ',' ' '
  }
  capture() { read -r X Y W H <<< "$(geometry)"; screencapture -x -R"$X,$Y,$W,$H" "$1"; }
  resize() { sips -Z "$SMALL" "$1" --out "$2" > /dev/null; }
  # crop <in> <out> <x> <y> <w> <h>, region in 1400px coordinates
  crop() {
    local f=$(( $(sips -g pixelWidth "$1" | awk '/pixelWidth/ {print $2}') ))
    sips -c $(($6 * f / SMALL)) $(($5 * f / SMALL)) --cropOffset $(($4 * f / SMALL)) $(($3 * f / SMALL)) "$1" --out "$2" > /dev/null
  }
  click_abs() { cliclick "c:$1,$2"; }
  hover_abs() { cliclick "m:$1,$2"; }
  scroll_abs() { die "scroll is not supported on macOS yet"; }
  keycode() {
    case $1 in
      console) echo "${CK3_CONSOLE_KEYCODE:-10}" ;; # ISO §/± key; ANSI ` key is 50
      space) echo 49 ;; enter) echo 36 ;; esc) echo 53 ;; tab) echo 48 ;;
      up) echo 126 ;; down) echo 125 ;; f10) echo 109 ;;
      1) echo 18 ;; 2) echo 19 ;; 3) echo 20 ;; 4) echo 21 ;; 5) echo 23 ;;
      *) die "unknown key: $1" ;;
    esac
  }
  press() { osascript -e "tell application \"System Events\" to key code $(keycode "$1")"; }
  typetext() {
    osascript -e 'on run argv' -e 'tell application "System Events" to keystroke (item 1 of argv)' -e 'end run' -- "$1"
  }
  launch_bin() { open -a "$BIN/ck3.app" --args -debug_mode; }
  running() { pgrep -x ck3 > /dev/null; }
  game_pid() { pgrep -x ck3 | head -1; }
  is_game() { [ "$(ps -p "$1" -o comm= 2>/dev/null | xargs basename 2>/dev/null)" = ck3 ]; }
elif [ "$OS" = Linux ]; then
  [ "${XDG_SESSION_TYPE:-x11}" = x11 ] || die "only X11 sessions are supported"
  # match the window class, not the title
  winid() {
    local w
    w=$(xdotool search --onlyvisible --class '^ck3$' | head -1)
    [ -n "$w" ] || die "CK3 window not found"
    echo "$w"
  }
  # input is sent to the window directly (synthetic events)
  activate() { WID=$(winid); }
  # origin 0 0: click coordinates are window-relative
  geometry() { xwininfo -id "$WID" | awk '/^ *Width/ {w=$NF} /^ *Height/ {h=$NF} END {print 0, 0, w, h}'; }
  capture() { import -window "$WID" -depth 8 -define png:compression-level=1 "$1"; }
  resize() { convert "$1" -resize "${SMALL}x" "$2"; }
  # crop <in> <out> <x> <y> <w> <h>, region in 1400px coordinates
  crop() {
    local f
    f=$(identify -format %w "$1")
    convert "$1" -crop "$(($5 * f / SMALL))x$(($6 * f / SMALL))+$(($3 * f / SMALL))+$(($4 * f / SMALL))" +repage "$2"
  }
  click_abs() { python3 -I "$(dirname "$0")/xclick.py" "$WID" "$1" "$2"; }
  hover_abs() { python3 -I "$(dirname "$0")/xclick.py" "$WID" "$1" "$2" hover; }
  scroll_abs() { python3 -I "$(dirname "$0")/xclick.py" "$WID" "$1" "$2" "$3" "$4"; }
  keyname() {
    case $1 in
      console) echo "${CK3_CONSOLE_KEY:-grave}" ;; # key below Esc
      space) echo space ;; enter) echo Return ;; esc) echo Escape ;; tab) echo Tab ;;
      up) echo Up ;; down) echo Down ;; f10) echo F10 ;;
      1|2|3|4|5) echo "$1" ;;
      *) die "unknown key: $1" ;;
    esac
  }
  press() { xdotool key --window "$WID" "$(keyname "$1")"; }
  typetext() { xdotool type --window "$WID" --delay 12 -- "$1"; }
  # redirect the subshell too: an inherited stdout pipe would block callers like `launch | tail`
  launch_bin() { (cd "$BIN" && exec nohup ./ck3 -debug_mode) < /dev/null > /dev/null 2>&1 & }
  # the game renames its main thread, so match the command line, not the process name
  running() { pgrep -f '(^|/)ck3( |$)' > /dev/null; }
  game_pid() { pgrep -f '(^|/)ck3( |$)' | head -1; }
  is_game() { [ -r "/proc/$1/cmdline" ] && tr '\0' ' ' < "/proc/$1/cmdline" | grep -Eq '(^|/)ck3( |$)'; }
else
  die "unsupported OS: $OS"
fi

# --- helpers ---------------------------------------------------------------

# Point the Unop descriptor at another checkout (e.g. a PR worktree); the original is kept in $MOD_ORIG.
set_mod() {
  local dir
  dir=$(cd "$1" && pwd -P) || die "no such directory: $1"
  safe_path "$dir"
  [ -f "$dir/descriptor.mod" ] || die "not a Unop checkout (no descriptor.mod): $dir"
  [ -f "$MOD_ORIG" ] || cp "$MOD" "$MOD_ORIG"
  local line
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in path=*) line="path=\"$dir\"" ;; esac
    printf '%s\n' "$line"
  done < "$MOD_ORIG" > "$MOD"
}

restore_mod() { if [ -f "$MOD_ORIG" ]; then cp "$MOD_ORIG" "$MOD"; rm "$MOD_ORIG"; fi; }

# Wait up to <timeout> s for a debug.log line containing <text>, logged at or after <HH:MM:SS>.
# Timestamps rather than line counts, since the game recreates the log on start.
wait_log() {
  local text=$1 since=$2 timeout=$3 i
  for ((i = 0; i < timeout; i++)); do
    awk -v t="$text" -v s="$since" 'index($0, t) && substr($0, 2, 8) >= s { f = 1 } END { exit !f }' \
      "$DEBUG_LOG" 2>/dev/null && return 0
    sleep 1
  done
  return 1
}

# The game's current screen, from the last "Setting idler" line: Frontend (main menu and New Game),
# Bookmark (a new game is being set up), Load Save, In Game. Loading logs a lot, so these lines are
# flushed at once; menu screens log nothing.
idler() { grep -a "Setting idler" "$DEBUG_LOG" 2>/dev/null | tail -1 | sed -n "s/.*Setting idler '\([^']*\)'.*/\1/p"; }

# Click <x> <y> up to <tries> times, until a "Setting idler '<idler>'" line is logged after the click.
click_until() {
  local x=$1 y=$2 idler=$3 tries=$4 i t
  for ((i = 0; i < tries; i++)); do
    t=$(date +%H:%M:%S)
    cmd_click "$x" "$y"
    wait_log "Setting idler '$idler'" "$t" 15 && return 0
  done
  return 1
}

# --- commands --------------------------------------------------------------

cmd_launch() {
  local playset="$CK3_USER_DIR/dlc_load.json" mod="" start
  if [ "${1:-}" = --mod ]; then mod=${2:?launch --mod <dir>}; fi
  running && die "CK3 is already running (the user or another agent is using it)"
  grep -q CrusaderKings3UnofficialPatch "$playset" || die "Unop is not enabled; select the playset in the launcher first"
  # Any other mod could change what a test sees. Debug Toggle only adds debug UI; CK3_EXTRA_MODS in
  # .env lists more mod names, separated by commas, e.g. a test mod. Each allows mods whose name starts with it.
  local m name e ok allowed=("Debug Toggle") extra=()
  IFS=, read -ra extra <<< "${CK3_EXTRA_MODS:-}"
  for e in ${extra[@]+"${extra[@]}"}; do
    e="${e#"${e%%[![:space:]]*}"}"; e="${e%"${e##*[![:space:]]}"}"   # trim
    [ -z "$e" ] || allowed+=("$e")
  done
  for m in $(grep -o '"mod/[^"]*\.mod"' "$playset" | tr -d '"'); do
    [ "$m" != mod/CrusaderKings3UnofficialPatch.mod ] || continue
    [ -f "$CK3_USER_DIR/$m" ] || die "the playset enables $m, which has no descriptor; select the Unop playset in the launcher"
    name=$(sed -n 's/^name="\(.*\)".*/\1/p' "$CK3_USER_DIR/$m" | head -1)
    ok=""
    for e in "${allowed[@]}"; do [[ "$name" != "$e"* ]] || ok=1; done
    [ -n "$ok" ] || die "the playset also enables $m ($name); keep only Unop, optionally Debug Toggle, and the mods in CK3_EXTRA_MODS (.env), and select it in the launcher"
  done
  restore_mod
  [ -z "$mod" ] || set_mod "$mod"
  echo "enabled mods: $(cat "$playset")"
  grep '^path=' "$MOD"
  start=$(date +%H:%M:%S)
  printf '0\n0\n' > "$SHOTS/.logmark"   # the game recreates its logs
  launch_bin
  # the frontend is up; history loads in the background (slowly while the window is unfocused),
  # which only Continue and Load wait for, not starting a new game
  wait_log "Setting idler 'Frontend'" "$start" 300 || die "main menu not ready after 300 s"
  game_pid > "$PIDFILE"
  sleep 2
  echo "main menu ready ($start -> $(date +%H:%M:%S)), debug mode on, pid $(cat "$PIDFILE")"
}

cmd_exit() {
  # kill the game that launch started (no exit dialog, no autosave), then restore the Unop descriptor;
  # --keep-saves keeps the saves that save made, to load one after the next launch
  local pid i keep=""
  case ${1:-} in --keep-saves) keep=1 ;; "") ;; *) die "exit [--keep-saves]" ;; esac
  pid=$(cat "$PIDFILE" 2>/dev/null) || pid=""
  if [ -n "$pid" ] && is_game "$pid"; then
    kill -9 "$pid"
    for ((i = 0; i < 30; i++)); do is_game "$pid" || break; sleep 1; done
    is_game "$pid" && die "pid $pid still running after kill"
  elif running; then
    die "CK3 is running but wasn't started by launch; not killing it"
  fi
  rm -f "$PIDFILE"
  restore_mod
  # delete the effect files that run copied and the saves that save and load made (the sandbox can't)
  [ ! -d "$CK3_USER_DIR/run" ] || find "$CK3_USER_DIR/run" -maxdepth 1 -type f -name 'claude_*' -delete
  [ -n "$keep" ] || [ ! -d "$SAVES" ] || find "$SAVES" -maxdepth 1 -type f -name 'claude_*.ck3' -delete
  grep '^path=' "$MOD"
}

cmd_wait() {
  case ${1:-} in
    game)
      # until the game's current screen is In Game; returns at once if it already is
      local i timeout=${2:-300}
      num "$timeout"
      for ((i = 0; i < timeout; i++)); do
        [ "$(idler)" != "In Game" ] || { sleep 3; echo "in game"; return 0; }
        sleep 1
      done
      die "game not loaded after $timeout s (screen: $(idler)); take a shot: on the main menu or the New Game screen, the clicks were lost" ;;
    [1-9]*)
      num "$1"
      [ "$1" -le 120 ] || die "wait at most 120 s"
      sleep "$1" ;;
    *) die "wait game [<seconds>] | wait <seconds>" ;;
  esac
}

cmd_start() {
  # New Game -> year tab -> bookmark -> featured character -> Start, then wait until loaded.
  # Positions are in 1400px screenshot coordinates (1.21). The New Game screen opens on the last used
  # bookmark, so every step is clicked. Menu clicks can't be confirmed from the logs, so each is sent
  # twice, which is harmless; Start is repeated until the log shows the game being set up.
  local tab bookmark char
  case ${1:-} in
    867) tab="515 16"; bookmark="88 264"; char="805 240" ;;   # Humble Origins: Rurik Rurikid
    1066) tab="668 16"; bookmark="88 148"; char="760 262" ;;  # Rags to Riches: Duke Vratislav
    1178) tab="822 16"; bookmark="88 323"; char="655 652" ;;  # Rise of the Bushi: Taira Kiyomori
    *) die "start <867|1066|1178>" ;;
  esac
  [ "$(idler)" = Frontend ] || die "start runs from the main menu (screen: $(idler))"
  cmd_mark
  cmd_click 327 303; sleep 2; cmd_click 327 303; sleep 2   # New Game
  cmd_click $tab; sleep 1; cmd_click $tab; sleep 2
  cmd_click $bookmark; sleep 1; cmd_click $bookmark; sleep 2
  cmd_click $char; sleep 1; cmd_click $char; sleep 1
  # the bookmark's name and date and the selected character, to Read if in doubt
  cmd_shot start_bookmark 1090 35 290 345 > /dev/null
  echo "bookmark: $SHOTS/start_bookmark_crop.png"
  click_until 1235 704 Bookmark 3 || die "Start didn't register; take a shot"
  cmd_wait game 120    # loading takes 15-55 s
}

cmd_save() {
  # save the running game as claude_<name>, from the open console; exit deletes it
  local name=${1:?save <name>} f size prev="" stable=0 i
  [[ "$name" =~ ^[A-Za-z0-9_-]+$ ]] || die "save name must be letters, digits, _ or -: $name"
  f="$SAVES/claude_$name.ck3"
  rm -f "$f"
  cmd_cmd "save claude_$name"
  # writing takes a few seconds; an exit before it's done would leave the save cut short
  for ((i = 0; i < 120; i++)); do
    sleep 1
    [ -f "$f" ] || continue
    size=$(wc -c < "$f" | tr -d ' ')
    if [ "$size" -gt 0 ] && [ "$size" = "$prev" ]; then stable=$((stable + 1)); else stable=0; fi
    [ "$stable" -lt 2 ] || { echo "saved as claude_$name ($size bytes)"; return 0; }
    prev=$size
  done
  die "save claude_$name wasn't written within 120 s; is the console open? take a shot"
}

cmd_load() {
  # From the main menu, load a save made with `save <name>`, or a .ck3 file from the repo or /tmp
  # (copied in as claude_<file>). Continue loads the save written last, so the save is made newest.
  local arg=${1:?load <name>|<file.ck3>} real target
  [ "$(idler)" = Frontend ] || die "load runs from the main menu (screen: $(idler)); exit and launch first"
  if [[ "$arg" == */* ]]; then
    [ -f "$arg" ] || die "not a regular file: $arg"
    exec 3< "$arg" || die "can't open: $arg"
    if [ "$OS" = Linux ]; then real=$(readlink /proc/self/fd/3); else real=$(cd "$(dirname "$arg")" && pwd -P)/$(basename "$arg"); fi
    [ -f "$real" ] || die "not a regular file: $arg"
    safe_path "$real"
    [[ "$real" == *.ck3 ]] || die "not a .ck3 save: $arg"
    target="$SAVES/claude_$(basename "$real")"
    cat <&3 > "$target"
    exec 3<&-
  else
    [[ "$arg" =~ ^[A-Za-z0-9_-]+$ ]] || die "save name must be letters, digits, _ or -: $arg"
    target="$SAVES/claude_$arg.ck3"
    [ -f "$target" ] || die "no save claude_$arg; make it with: save $arg"
    touch "$target"
  fi
  echo "loading $(basename "$target")"
  cmd_mark
  # Continue stays greyed out until the history has loaded, so keep clicking it
  click_until 327 259 "Load Save" 6 || die "Continue didn't start loading; take a shot"
  cmd_wait game 120
}

cmd_shot() {
  local name=${1:?shot <name> [<x> <y> <w> <h>]}
  [[ "$name" =~ ^[A-Za-z0-9_-]+$ ]] || die "shot name must be letters, digits, _ or -: $name"
  [ $# -lt 5 ] || num "$2" "$3" "$4" "$5"
  activate
  capture "$SHOTS/$name.png"
  if [ $# -ge 5 ]; then
    # a region given in 1400px coordinates, at full resolution
    crop "$SHOTS/$name.png" "$SHOTS/${name}_crop.png" "$2" "$3" "$4" "$5"
    echo "$SHOTS/${name}_crop.png"
  else
    resize "$SHOTS/$name.png" "$SHOTS/${name}_small.png"
    echo "$SHOTS/${name}_small.png"
  fi
  rm -f "$SHOTS/$name.png"  # full-size captures are 6-16 MB each
}

cmd_click() {
  local sx=${1:?click <x> <y>} sy=${2:?click <x> <y>} X Y W H
  num "$sx" "$sy"
  activate
  read -r X Y W H <<< "$(geometry)"
  click_abs $((X + sx * W / SMALL)) $((Y + sy * W / SMALL))
}

cmd_hover() {
  local sx=${1:?hover <x> <y>} sy=${2:?hover <x> <y>} X Y W H
  num "$sx" "$sy"
  activate
  read -r X Y W H <<< "$(geometry)"
  hover_abs $((X + sx * W / SMALL)) $((Y + sy * W / SMALL))
}

cmd_scroll() {
  local usage="scroll <x> <y> <up|down> [<steps>]" sx=${1:-} sy=${2:-} dir=${3:-} n=${4:-5} X Y W H
  num "$sx" "$sy" "$n"
  case "$dir" in up|down) ;; *) die "$usage" ;; esac
  [ "$n" -ge 1 ] && [ "$n" -le 50 ] || die "scroll 1 to 50 steps"
  activate
  read -r X Y W H <<< "$(geometry)"
  scroll_abs $((X + sx * W / SMALL)) $((Y + sy * W / SMALL)) "$dir" "$n"
}

cmd_key() { activate; for k in "$@"; do press "$k"; sleep 0.3; done; }

cmd_cmd() {
  local line=${1:?cmd <console line>}
  [ ${#line} -le $MAXLINE ] || die "line is ${#line} chars, limit is $MAXLINE; use a run file"
  activate; typetext "$line"; sleep 0.3; press enter
}

cmd_run() {
  local src=${1:?run <effect file>} name real
  # Open first, then check the file that was actually opened, so it can't be swapped for a
  # symlink between the check and the copy. Check for a regular file first, so a FIFO can't block the open.
  [ -f "$src" ] || die "not a regular file: $src"
  exec 3< "$src" || die "can't open: $src"
  # TODO: on macOS this resolves only the directory, so a symlink as the last component passes;
  # compare the device and inode of /dev/fd/3 and the resolved path there (stat -L -f %d:%i).
  if [ "$OS" = Linux ]; then real=$(readlink /proc/self/fd/3); else real=$(cd "$(dirname "$src")" && pwd -P)/$(basename "$src"); fi
  [ -f "$real" ] || die "not a regular file: $src"
  safe_path "$real"
  name="claude_$(date +%Y%m%d_%H%M%S)_$(basename "$real")"
  mkdir -p "$CK3_USER_DIR/run"
  { printf '\xef\xbb\xbf'; cat <&3; } > "$CK3_USER_DIR/run/$name"
  exec 3<&-
  echo "run/$name"
  cmd_cmd "run $name"
}

cmd_mark() {
  for l in error debug; do wc -l < "$CK3_USER_DIR/logs/$l.log" | tr -d ' '; done > "$SHOTS/.logmark"
}

cmd_new() {
  # log lines added since the last mark, optionally only those containing <text>
  local log=${1:-error} text=${2:-} idx n cur
  case "$log" in error) idx=1 ;; debug) idx=2 ;; *) die "new [error|debug] [<text>]" ;; esac
  n=$(sed -n "${idx}p" "$SHOTS/.logmark" 2>/dev/null || echo 0)
  cur=$(wc -l < "$CK3_USER_DIR/logs/$log.log")
  [ "$cur" -ge "$n" ] || n=0   # log was recreated by a game restart
  if [ -n "$text" ]; then
    tail -n +$((n + 1)) "$CK3_USER_DIR/logs/$log.log" | grep -a -F -- "$text" || true
  else
    tail -n +$((n + 1)) "$CK3_USER_DIR/logs/$log.log"
  fi
}

case ${1:-} in
  launch|start|wait|exit|shot|click|hover|scroll|key|cmd|run|save|load|mark|new) c=$1; shift; "cmd_$c" "$@" ;;
  *) sed -n '2,5p' "$0"; echo "usage: ck3.sh launch [--mod <dir>] | start <867|1066|1178> | wait game [<seconds>] | wait <seconds> | exit | shot <name> [<x> <y> <w> <h>] | click <x> <y> | hover <x> <y> | scroll <x> <y> <up|down> [<steps>] | key <key>... | cmd <line> | run <file> | save <name> | load <name>|<file.ck3> | mark | new [error|debug] [<text>]"; exit 1 ;;
esac
