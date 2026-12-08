#!/usr/bin/env bash
# macos.sh: sets the macOS preferences this setup expects. The last step of setup.sh;
# safe to run twice (a value already set is left alone, nothing restarts for it).
#
#   ./macos.sh            apply; exit status 1 when a value could not be written
#   ./macos.sh --check    report only, change nothing; exit status 1 when a value differs
#                         (health-check.sh and setup.sh run this)
#   ./macos.sh --save     read what the files in macos/ name off this Mac, change nothing else
#   ./macos.sh --save N…  the same, and take on the system shortcuts N… (their whole entries)
#   ./macos.sh --dry-run  print the commands instead of running them
#   ./macos.sh --verbose  also print what was already fine
#
# Single values are one `defaults` line each. Nested ones (the system keyboard shortcuts,
# the keyboard layouts) have a file per key in macos/ that names only what this setup sets:
# those shortcuts field by field, those layouts. Only that is compared and written, every
# other shortcut and layout on the Mac stays (lib/nested.jq). To take on a shortcut: change
# it in System Settings, ./macos.sh --save <its number>, commit; the number is the entry that
# changed in `defaults read com.apple.symbolichotkeys` (before and after). The health check
# warns while the Mac and the files differ.
#
# Most values apply at the next login, the menu bar spacing included; nothing here logs
# you out. Dock and Finder are restarted when one of their values changed (Finder windows
# close), so theirs apply at once. The screen zoom lines write com.apple.universalaccess,
# which macOS allows only from a terminal with Full Disk Access (System Settings → Privacy
# & Security): without it they are reported and the rest still runs.
#
# Adapted from https://github.com/scorphus/scorphiles (macos.sh) by Pablo Aguiar.
# Apache License 2.0, full text in LICENSES/scorphiles-Apache-2.0.txt.
# Changes: the preferences chosen for this setup, every value is read before it is
# written, --check and --dry-run, lib/common.sh output, no sudo. macOS /bin/bash 3.2.

set -u

DOT="$(cd "$(dirname "$0")" && pwd -P)"
. "$DOT/lib/common.sh"
NESTED_DIR="$DOT/macos"

# Nested values: <domain> <key>, one macos/<key>.plist each
NESTED="com.apple.symbolichotkeys AppleSymbolicHotKeys
com.apple.HIToolbox AppleEnabledInputSources"

usage_error() { printf '%s (try --help)\n' "$1"; exit 2; }

MODE=apply
SAVE_IDS="" # shortcut numbers to take on with --save
for option in "$@"; do
  case $option in
    --check) MODE=check ;;
    --save) MODE=save ;;
    --dry-run) MODE=dry ;;
    --verbose) VERBOSE=1 ;;
    -h | --help) sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *[!0-9]* | "") usage_error "unknown option: $option" ;;
    *) SAVE_IDS="$SAVE_IDS $option" ;;
  esac
done
[ -z "$SAVE_IDS" ] || [ $MODE = save ] || usage_error "shortcut numbers go with --save"
IDS="$(jq -cn '$ARGS.positional' --args $SAVE_IDS)"

RESTART="" # programs whose values changed, restarted at the end

# ── Single values ─────────────────────────────────────────────

# What `defaults read` prints for a value written with this type
stored() {
  case "$1 $2" in
    "-bool true") echo 1 ;;
    "-bool false") echo 0 ;;
    *) echo "$2" ;;
  esac
}

restart_for() {
  case $1 in
    com.apple.dock) RESTART="$RESTART Dock" ;;
    com.apple.finder) RESTART="$RESTART Finder" ;;
  esac
}

# set_value <scope> <domain> <key> <type> <value> <what>: write one value unless it is
# already set; scope is "" or -currentHost (a value kept per Mac)
set_value() {
  local scope=$1 domain=$2 key=$3 type=$4 value=$5 what=$6 current
  current="$(defaults $scope read "$domain" "$key" 2>/dev/null)"
  if [ "$current" = "$(stored "$type" "$value")" ]; then
    ok "$what"
    return
  fi
  case $MODE in
    check) fail "$what: is ${current:-unset}" ;;
    dry) text "$C_DIM\$ defaults ${scope:+$scope }write $domain $key $type $value$C_RESET" ;;
    apply)
      if defaults $scope write "$domain" "$key" "$type" "$value" 2>/dev/null; then
        did "$what"
        restart_for "$domain"
      else
        warn "$what: could not write $domain (Full Disk Access for this terminal?)"
      fi ;;
  esac
}

pref() { set_value "" "$@"; }
hostpref() { set_value -currentHost "$@"; }

set_values() {
  pref -g KeyRepeat -int 2 "keyboard: fastest key repeat"
  pref -g InitialKeyRepeat -int 15 "keyboard: shortest delay before the repeat"
  pref -g AppleKeyboardUIMode -int 2 "keyboard: Tab moves through all controls, not only text boxes and lists"

  pref com.apple.AppleMultitouchTrackpad Clicking -bool true "trackpad: tap to click"
  hostpref -g com.apple.mouse.tapBehavior -int 1 "trackpad: tap to click (per Mac)"

  pref com.apple.universalaccess closeViewScrollWheelToggle -bool true "screen zoom: scrolling with a modifier key zooms"
  pref com.apple.AppleMultitouchTrackpad HIDScrollZoomModifierMask -int 262144 "screen zoom: the modifier is Ctrl"

  pref -g AppleInterfaceStyle -string Dark "appearance: dark mode"
  pref -g AppleIconAppearanceTheme -string RegularDark "appearance: dark app icons"

  pref com.apple.dock autohide -bool true "Dock: hidden until the pointer reaches it"
  pref com.apple.dock appswitcher-all-displays -bool true "Dock: ⌘Tab on every display"
  local corner
  for corner in tl tr bl br; do
    pref com.apple.dock "wvous-$corner-corner" -int 1 "Dock: hot corner $corner off"
    pref com.apple.dock "wvous-$corner-modifier" -int 0 "Dock: hot corner $corner needs no modifier"
  done
  pref com.apple.WindowManager EnableTiledWindowMargins -bool false "windows: tiled windows touch each other and the edges"

  hostpref -g NSStatusItemSpacing -int 0 "menu bar: items packed tight (per Mac)"
  hostpref -g NSStatusItemSelectionPadding -int 0 "menu bar: no padding around a selected item (per Mac)"

  pref com.apple.finder ShowPathbar -bool true "Finder: path bar"
  pref com.apple.finder ShowStatusBar -bool true "Finder: status bar"
}

# ── Nested values ─────────────────────────────────────────────

# The values travel as JSON; lib/nested.jq decides what a file changes

key_written() { defaults read "$1" "$2" >/dev/null 2>&1; }

# This Mac's value of <domain> <key>; null when it was never written. Fails when the key is
# there but can't be read as JSON: taken for null, a file would replace all of it
live_json() {
  key_written "$1" "$2" || { echo null; return; }
  defaults export "$1" - 2>/dev/null | plutil -extract "$2" json -o - - 2>/dev/null
}

unreadable() { fail "$1: this Mac's value can't be read as JSON, left as it is"; }

file_json() { plutil -convert json -o - "$1"; }

# nested <expression> <live> <wanted>: a lib/nested.jq expression over the two values
nested() {
  jq -c -r -n -L "$DOT/lib" --argjson live "$2" --argjson wanted "$3" --argjson ids "$IDS" \
    "include \"nested\"; $1"
}

to_xml() { plutil -convert xml1 -o - -; }

save_nested() {
  local domain=$1 key=$2 file="$NESTED_DIR/$2.plist" live wanted=null unknown xml
  live="$(live_json "$domain" "$key")" || { unreadable "$key"; return; }
  if [ -f "$file" ] && ! wanted="$(file_json "$file")"; then
    fail "macos/$key.plist is not a valid plist"
    return
  fi
  unknown="$(nested 'unknown($live; $ids)' "$live" "$wanted")"
  if [ -n "$unknown" ]; then
    fail "$key: this Mac has no entry $unknown (the shortcut's number, see --help)"
    return
  fi
  if [ "$(nested 'saved($live; $wanted; $ids) | length' "$live" "$wanted")" -eq 0 ]; then
    info "$key: nothing to save (./macos.sh --save <shortcut number> takes one on)"
    return
  fi
  xml="$(nested 'saved($live; $wanted; $ids)' "$live" "$wanted" | to_xml)" || {
    fail "$key could not be converted for macos/$key.plist"
    return
  }
  if [ -f "$file" ] && [ "$xml" = "$(cat "$file")" ]; then
    ok "macos/$key.plist already as on this Mac"
    return
  fi
  mkdir -p "$NESTED_DIR"
  printf '%s\n' "$xml" >"$file"
  did "macos/$key.plist saved from this Mac"
}

# write_nested <domain> <key> <json> <what>: replace the key with the merged value
write_nested() {
  local xml
  if xml="$(printf '%s' "$3" | to_xml)" && defaults write "$1" "$2" "$xml" 2>/dev/null; then
    did "$2: $4 set from macos/$2.plist"
  else
    warn "$2: could not write $1"
  fi
}

set_nested() {
  local domain=$1 key=$2 file="$NESTED_DIR/$2.plist" live wanted missing
  if [ ! -f "$file" ]; then
    warn "macos/$key.plist missing (./macos.sh --save <shortcut number> writes it)"
    return
  fi
  live="$(live_json "$domain" "$key")" || { unreadable "$key"; return; }
  if ! wanted="$(file_json "$file")" || ! missing="$(nested 'unset_text($live; $wanted)' "$live" "$wanted")"; then
    fail "macos/$key.plist could not be compared with this Mac (not a valid plist?)"
    return
  fi
  if [ -z "$missing" ]; then
    ok "$key as in macos/$key.plist"
    return
  fi
  case $MODE in
    check) warn "$key: $missing not as in macos/$key.plist (./macos.sh sets them; changed in System Settings on purpose? ./macos.sh --save)" ;;
    dry) text "$C_DIM\$ defaults write $domain $key <this Mac's value with $missing from macos/$key.plist>$C_RESET" ;;
    apply) write_nested "$domain" "$key" "$(nested 'merged($live; $wanted)' "$live" "$wanted")" "$missing" ;;
  esac
}

for_each_nested() {
  local domain key
  while read -r domain key; do "$1" "$domain" "$key"; done <<<"$NESTED"
}

# ── Main ──────────────────────────────────────────────────────

restart_changed() {
  local program
  for program in $(printf '%s\n' $RESTART | sort -u); do
    killall "$program" 2>/dev/null && did "$program restarted"
  done
}

set_all() {
  [ $MODE = dry ] && info "dry run: nothing is changed"
  set_values
  for_each_nested set_nested
  [ $MODE = apply ] || return 0
  restart_changed
  if [ "$CHANGES" -gt 0 ]; then info "most of these apply at the next login (nothing here logs you out)"; fi
}

main() {
  if [ $MODE = save ]; then for_each_nested save_nested; else set_all; fi
  [ "$FAILS" -eq 0 ] && [ "$WARNS" -eq 0 ]
}

main
