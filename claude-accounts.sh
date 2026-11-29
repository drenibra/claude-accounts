#!/bin/bash
#
# claude-accounts.sh — a "Claude Accounts" picker for the Claude desktop app (macOS).
#
# Each account gets its own data folder (~/Library/Application Support/<folder>) and Claude
# is opened on it with --user-data-dir, so every account keeps its own sign-in and several
# can be open at once. This script keeps the list of accounts and builds:
#
#   ~/Applications/Claude Accounts.app                 the picker ("Open Claude as:")
#   ~/Applications/Claude Accounts/Claude – <label>.app  one launcher per account
#   ~/Applications/Claude Accounts/accounts.tsv         the list: label <TAB> data folder
#
#   claude-accounts.sh list                    show accounts and what is installed (read-only)
#   claude-accounts.sh add <label> [--main | --dir <folder>]
#                                              add an account. --main = the account already
#                                              signed in to the normal Claude app (folder
#                                              "Claude"); default folder is Claude-<label>
#   claude-accounts.sh remove <label>          take an account off the list (its data folder
#                                              and sign-in are kept)
#   claude-accounts.sh default <label>         preselect this account in the picker
#   claude-accounts.sh build                   (re)build the picker and the launchers
#   claude-accounts.sh open <label>            open Claude as that account now
#
# add / remove / default only edit the list: run `build` afterwards.
# Nothing here ever deletes a data folder.
#
# Needs only what macOS ships: bash 3.2, osacompile, codesign.
# Testing: CLAUDE_ACCOUNTS_ROOT (default ~/Applications), CLAUDE_ACCOUNTS_SUPPORT
# (default ~/Library/Application Support, used by list/open only), CLAUDE_APP (path to
# Claude.app, for the icon).

set -euo pipefail

ROOT="${CLAUDE_ACCOUNTS_ROOT:-$HOME/Applications}"
SUPPORT="${CLAUDE_ACCOUNTS_SUPPORT:-$HOME/Library/Application Support}"
DIR="$ROOT/Claude Accounts"
CHOOSER="$ROOT/Claude Accounts.app"
LIST="$DIR/accounts.tsv"
DEFAULT_FILE="$DIR/default.txt"
STAMP="$DIR/.built"
SOURCE="$DIR/chooser-source.applescript"
MARKER="claude-accounts-generated"
PREFIX="Claude – "
TAB=$'\t'

LABEL_RE='^[A-Za-z0-9][A-Za-z0-9 ._-]{0,39}$'
FOLDER_RE='^Claude[A-Za-z0-9._-]{0,60}$'

die() { echo "ERROR: $*" >&2; exit 1; }
lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

check_label() {
  [[ "$1" =~ $LABEL_RE ]] || die "bad label '$1': use letters, digits, spaces, . _ - (max 40, starts with a letter or digit)"
  case "$1" in *" "|*.) die "bad label '$1': must not end with a space or a dot";; esac
}

# Prints "label<TAB>folder" lines; nothing if there is no list yet.
accounts() { [ -f "$LIST" ] && grep -v '^[[:space:]]*$' "$LIST" || true; }

count() { accounts | wc -l | tr -d ' '; }

# Exact label as stored, matched case-insensitively (file names on macOS ignore case).
stored_label() {
  local want l f
  want=$(lower "$1")
  while IFS="$TAB" read -r l f; do
    if [ "$(lower "$l")" = "$want" ]; then printf '%s' "$l"; return 0; fi
  done < <(accounts)
  return 1
}

folder_of() {
  local l f
  while IFS="$TAB" read -r l f; do
    if [ "$l" = "$1" ]; then printf '%s' "$f"; return 0; fi
  done < <(accounts)
  return 1
}

# The list can be edited by hand, so check every line before anything is built from it:
# a missing or odd folder name would point Claude at the wrong folder.
validate() {
  local l f n=0 seen_l="|" seen_f="|" kl kf
  while IFS="$TAB" read -r l f; do
    n=$((n + 1))
    [[ "$l" =~ $LABEL_RE ]] || die "line $n of $LIST: bad label '$l' (fix or delete that line; nothing was changed)"
    case "$l" in *" "|*.) die "line $n of $LIST: label '$l' ends with a space or a dot (nothing was changed)";; esac
    [[ "$f" =~ $FOLDER_RE ]] || die "line $n of $LIST: '$l' has a bad or missing folder '$f' (fix or delete that line; nothing was changed)"
    kl=$(lower "$l"); kf=$(lower "$f")
    case "$seen_l" in *"|$kl|"*) die "$LIST: label '$l' is listed twice (nothing was changed)";; esac
    case "$seen_f" in *"|$kf|"*) die "$LIST: folder '$f' is listed twice (nothing was changed)";; esac
    seen_l="$seen_l$kl|"; seen_f="$seen_f$kf|"
  done < <(accounts)
}

default_label() {
  local d=""
  [ -f "$DEFAULT_FILE" ] && d=$(head -n 1 "$DEFAULT_FILE")
  if [ -n "$d" ] && stored_label "$d" >/dev/null; then stored_label "$d"; return 0; fi
  accounts | head -n 1 | cut -f 1
}

state_sum() { { accounts; echo "default=$(default_label)"; } | cksum; }

claude_app() {
  local p
  for p in "${CLAUDE_APP:-}" "/Applications/Claude.app" "$HOME/Applications/Claude.app"; do
    if [ -n "$p" ] && [ -d "$p" ]; then printf '%s' "$p"; return 0; fi
  done
  return 1
}

# An app this script may replace: one it built, or an older hand-built launcher of the same kind.
is_ours() {
  [ -e "$1/Contents/Resources/$MARKER" ] && return 0
  local scpt="$1/Contents/Resources/Scripts/main.scpt"
  [ -f "$scpt" ] && osadecompile "$scpt" 2>/dev/null | grep -q -- '--user-data-dir' && return 0
  return 1
}

# Give the applet Claude's icon (copied from the installed app; skipped if Claude is not found).
apply_icon() {
  local app="$1" claude icon_name icon
  claude=$(claude_app) || return 0
  icon_name=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIconFile" "$claude/Contents/Info.plist" 2>/dev/null) || return 0
  icon="$claude/Contents/Resources/${icon_name%.icns}.icns"
  [ -f "$icon" ] || return 0
  cp "$icon" "$app/Contents/Resources/applet.icns"
  # The stock applet's asset catalog would win over applet.icns.
  rm -f "$app/Contents/Resources/Assets.car"
  /usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$app/Contents/Info.plist" >/dev/null 2>&1 || true
}

WORK=""
cleanup() { [ -z "$WORK" ] || rm -rf "$WORK"; }
trap cleanup EXIT

# Refuse to replace an app this tool did not build.
check_target() {
  if [ -e "$1" ] && ! is_ours "$1"; then
    die "'$1' exists and was not built by this tool; move it away first (nothing was changed)"
  fi
}

# compile <applescript file> <target .app>: build in the work dir, then swap the target in.
compile() {
  local src="$1" target="$2" out
  out="$WORK/$(basename "$target")"
  osacompile -o "$out" "$src" >/dev/null 2>&1 || die "osacompile failed for $(basename "$target")"
  : > "$out/Contents/Resources/$MARKER"
  apply_icon "$out"
  codesign --force -s - "$out" >/dev/null 2>&1 || echo "WARN: could not re-sign $(basename "$target")" >&2
  rm -rf "$target"
  mv "$out" "$target"
  touch "$target"
}

launch_line() { # the AppleScript that opens Claude on the folder expression in $1
  printf 'do shell script "open -n -a Claude --args --user-data-dir=" & quoted form of (POSIX path of (path to home folder) & "Library/Application Support/" & %s)\n' "$1"
}

cmd_list() {
  local n l f d state
  n=$(count)
  d=$(default_label)
  echo "ACCOUNTS: $n${d:+ (default: $d)}"
  while IFS="$TAB" read -r l f; do
    if [ -d "$SUPPORT/$f" ]; then state="data folder exists"; else state="new - sign in on first open"; fi
    [ -d "$DIR/$PREFIX$l.app" ] || state="$state, launcher missing"
    if ! [[ "$l" =~ $LABEL_RE && "$f" =~ $FOLDER_RE ]]; then state="INVALID LINE - fix or delete it in accounts.tsv"; fi
    printf '  %-24s %-28s %s\n' "$l" "$f" "$state"
  done < <(accounts)
  if [ -d "$CHOOSER" ]; then echo "CHOOSER: installed ($CHOOSER)"; else echo "CHOOSER: missing"; fi
  if [ "$n" = 0 ]; then echo "BUILD: nothing to build (add an account first)"
  elif [ -f "$STAMP" ] && [ "$(cat "$STAMP")" = "$(state_sum)" ] && [ -d "$CHOOSER" ]; then echo "BUILD: up to date"
  else echo "BUILD: needed (run: build)"; fi
  if claude_app >/dev/null; then echo "CLAUDE_APP: $(claude_app)"; else echo "CLAUDE_APP: not found (install Claude first; launchers get a plain icon)"; fi
}

cmd_add() {
  [ $# -ge 1 ] || die "usage: add <label> [--main | --dir <folder>]"
  local label="$1" folder="" l f
  shift
  check_label "$label"
  while [ $# -gt 0 ]; do
    case "$1" in
      --main) folder="Claude"; shift;;
      --dir) [ $# -ge 2 ] || die "--dir needs a folder name"; folder="$2"; shift 2;;
      *) die "unknown option '$1'";;
    esac
  done
  [ -n "$folder" ] || folder="Claude-$(lower "$label" | tr -s ' ' '-')"
  [[ "$folder" =~ $FOLDER_RE ]] || die "bad folder '$folder': a name starting with Claude, made of letters, digits, . _ -"
  if stored_label "$label" >/dev/null; then die "'$(stored_label "$label")' is already on the list"; fi
  while IFS="$TAB" read -r l f; do
    [ "$(lower "$f")" != "$(lower "$folder")" ] || die "folder '$f' already belongs to '$l'"
  done < <(accounts)
  mkdir -p "$DIR"
  # A hand-edited list may lack its final newline; do not glue the new line onto the last one.
  if [ -s "$LIST" ] && [ -n "$(tail -c 1 "$LIST")" ]; then echo >> "$LIST"; fi
  printf '%s\t%s\n' "$label" "$folder" >> "$LIST"
  echo "ADDED: $label -> $folder"
  if [ -d "$SUPPORT/$folder" ]; then echo "NOTE: $folder already exists; whatever account is signed in there is reused"
  else echo "NOTE: $folder is new; the first open shows Claude's sign-in screen"; fi
  echo "NEXT: build"
}

cmd_remove() {
  [ $# -eq 1 ] || die "usage: remove <label>"
  local label folder l f tmp
  label=$(stored_label "$1") || die "'$1' is not on the list"
  folder=$(folder_of "$label")
  tmp=$(mktemp "$DIR/.list.XXXXXX")
  while IFS="$TAB" read -r l f; do
    [ "$l" = "$label" ] || printf '%s\t%s\n' "$l" "$f" >> "$tmp"
  done < <(accounts)
  mv "$tmp" "$LIST"
  echo "REMOVED: $label (its data folder is kept: $SUPPORT/$folder)"
  echo "NEXT: build"
}

cmd_default() {
  [ $# -eq 1 ] || die "usage: default <label>"
  local label
  label=$(stored_label "$1") || die "'$1' is not on the list"
  printf '%s\n' "$label" > "$DEFAULT_FILE"
  echo "DEFAULT: $label"
  echo "NEXT: build"
}

cmd_build() {
  command -v osacompile >/dev/null || die "osacompile not found (this tool is macOS only)"
  local n l f d labels="" folders="" src app name
  n=$(count)
  [ "$n" -gt 0 ] || die "no accounts yet: add one first"
  validate
  mkdir -p "$DIR"
  d=$(default_label)
  check_target "$CHOOSER"
  while IFS="$TAB" read -r l f; do check_target "$DIR/$PREFIX$l.app"; done < <(accounts)
  WORK=$(mktemp -d "$DIR/.build.XXXXXX")
  src="$WORK/launcher.applescript"

  while IFS="$TAB" read -r l f; do
    launch_line "\"$f\"" > "$src"
    compile "$src" "$DIR/$PREFIX$l.app"
    echo "BUILT: $PREFIX$l.app -> $f"
    labels="$labels${labels:+, }\"$l\""
    folders="$folders${folders:+, }\"$f\""
  done < <(accounts)

  # Launchers of accounts that are no longer on the list.
  for app in "$DIR/$PREFIX"*.app; do
    [ -d "$app" ] || continue
    name=$(basename "$app" .app); name="${name#"$PREFIX"}"
    if ! folder_of "$name" >/dev/null && is_ours "$app"; then
      rm -rf "$app"
      echo "REMOVED: launcher $PREFIX$name.app (account no longer on the list)"
    fi
  done

  {
    echo "set labels to {$labels}"
    echo "set dirs to {$folders}"
    echo "set picked to choose from list labels with title \"Claude\" with prompt \"Open Claude as:\" default items {\"$d\"} OK button name \"Open\""
    echo "if picked is false then return"
    echo "repeat with i from 1 to count of labels"
    echo "	if item i of labels is (item 1 of picked) then"
    printf '		'; launch_line "item i of dirs"
    echo "	end if"
    echo "end repeat"
  } > "$SOURCE"
  compile "$SOURCE" "$CHOOSER"
  echo "BUILT: Claude Accounts.app (accounts: $n, default: $d)"

  state_sum > "$STAMP"
  echo "DONE: open \"$CHOOSER\" (or search Spotlight for Claude Accounts)"
}

cmd_open() {
  [ $# -eq 1 ] || die "usage: open <label>"
  local label folder
  validate
  label=$(stored_label "$1") || die "'$1' is not on the list"
  folder=$(folder_of "$label")
  open -n -a Claude --args "--user-data-dir=$SUPPORT/$folder"
  echo "OPENED: Claude as $label ($folder)"
}

cmd="${1:-list}"
[ $# -gt 0 ] && shift
case "$cmd" in
  list) cmd_list;;
  add) cmd_add "$@";;
  remove) cmd_remove "$@";;
  default) cmd_default "$@";;
  build) cmd_build;;
  open) cmd_open "$@";;
  -h|--help|help) sed -n '3,30p' "$0" | sed 's/^# \{0,1\}//';;
  *) die "unknown command '$cmd' (list | add | remove | default | build | open)";;
esac
