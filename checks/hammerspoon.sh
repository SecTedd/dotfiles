# Health check, section "Hammerspoon": the app, its helpers, and what the running
# config answers.

HS_CONFIG="$CONFIG/hammerspoon"

# hs_query <name>: checks/hammerspoon/<name>.lua, run by the running Hammerspoon. Each is
# a read-only question answered as KEY=value lines (hard timeout: the hs CLI can hang; it
# also waits on a non-tty stdin)
hs_query() {
  with_timeout 10 hs -t 5 -c "assert(loadfile('$DOT/checks/hammerspoon/$1.lua', 't', _ENV))()" 2>&1 </dev/null
}

# The running config as a whole; asked once more if the first answer did not come through
hammerspoon_report() {
  local report rc try
  for try in 1 2; do
    report="$(hs_query report)"
    rc=$?
    printf '%s\n' "$report" | grep -q '^DIR=' && break
  done
  printf '%s\n' "$report"
  return "$rc"
}

check_hammerspoon_report() {
  local report=$1

  if has_line "$report" 'ACC=true'; then
    ok "Accessibility permission granted"
  else
    fail "Accessibility permission missing (hotkeys, scrolling, windows won't work)"
  fi

  if has_line "$report" "DIR=$HS_CONFIG"; then
    ok "loaded from ~/.config/hammerspoon"
  else
    fail "Hammerspoon runs another config: $(value_of "$report" DIR)"
  fi

  if has_line "$report" 'ERRS=0'; then
    ok "no errors in the Hammerspoon console"
  else
    warn "errors in the Hammerspoon console (may be from earlier reloads):"
    detail "$(value_of "$report" ERRLINE | tail -5)"
  fi

  local syntax_errors checked
  syntax_errors="$(value_of "$report" SYNTAX)"
  checked="$(value_of "$report" LUAFILES)"
  if [ -n "$syntax_errors" ]; then
    fail "Hammerspoon Lua syntax errors:"
    detail "$syntax_errors"
  elif [ "${checked:-0}" -gt 0 ]; then
    ok "Lua syntax of the $checked Hammerspoon files (Lua 5.4)"
  else
    fail "Lua syntax of the Hammerspoon files was not checked (Hammerspoon found none)"
  fi

  local loaded failed
  loaded="$(value_of "$report" MODULES)"
  failed="$(value_of "$report" FAILED)"
  if [ -n "$loaded" ] && [ -z "$failed" ]; then
    ok "modules loaded: $loaded"
  else
    fail "modules failed to load: ${failed:-none loaded}"
  fi

  if has_line "$report" 'WATCHER=true'; then
    ok "auto-reload watcher active"
  else
    fail "auto-reload watcher not running"
  fi

  local registered tmux_entries
  registered="$(value_of "$report" SHORTCUTS)"
  tmux_entries="$(value_of "$report" TMUXENTRIES)"
  if [ "${registered:-0}" -ge 10 ]; then
    ok "shortcut panel: $registered Hammerspoon shortcuts registered, $tmux_entries tmux bindings with notes readable"
  else
    fail "shortcut panel: only ${registered:-0} Hammerspoon shortcuts registered"
  fi

  if [ "$(value_of "$report" OPENWAITS)" = "0" ]; then
    ok "shortcut panel: collecting its entries waits for no program (tmux's keys as last read)"
  else
    fail "shortcut panel: collecting its entries runs a program and waits for it, on every opening"
  fi

  case "$(value_of "$report" PANELTIMER)" in
    false) ok "shortcut panel: closed, so no list is being read again (no refresh timer)" ;;
    open) info "shortcut panel is open: its refresh timer was not checked" ;;
    *) fail "shortcut panel: a list's refresh timer runs although the panel is closed" ;;
  esac

  if [ -f "$HS_CONFIG/modules/panel/panel.html" ]; then
    ok "shortcut panel page (modules/panel/panel.html) present"
  else
    fail "modules/panel/panel.html missing"
  fi
}

# The centered window sizes (modules/windows/steps.lua) on sample frames, in Hammerspoon's
# own Lua: the table runs from full size down, the next step is picked with a tolerance,
# the ends give nothing, a step's frame is centered on its screen
check_window_steps() {
  local report bad="" expected
  report="$(hs_query window_steps)"
  for expected in ORDERED=true FULL_SMALLER=true FULL_LARGER=true TOLERANT=true SMALLEST_SMALLER=true \
      FRAME=110,45,800,450 CENTERED=360,220,300,100; do
    has_line "$report" "$expected" || bad="$bad $expected"
  done
  if [ -z "$bad" ]; then
    ok "window size steps (⌃⌥+ / ⌃⌥-): order, next step with tolerance, ends, centered frame"
  else
    fail "window size steps (modules/windows/steps.lua) wrong:$bad"
    detail "$report"
  fi
}

# The window keys leave this config's own overlays alone (core/focused.lua), on stand-in
# windows: only a window of Hammerspoon without a title bar counts as an overlay
check_focused_window() {
  local report bad="" expected
  report="$(hs_query focused_window)"
  for expected in PANEL=true OWN_STANDARD=false OTHER_BORDERLESS=false NO_APP=false USED_BY=2; do
    has_line "$report" "$expected" || bad="$bad $expected"
  done
  if [ -z "$bad" ]; then
    ok "window keys and window mode leave Hammerspoon's own panel alone (core/focused.lua)"
  else
    fail "the window the window keys act on (core/focused.lua, modules/windows.lua, modules/windowmode.lua) wrong:$bad"
    detail "$report"
  fi
}

# The menu bar icons (core/icon.lua): both switches carry drawn images of the expected size
# (the drawing's width plus the margins, 16 pt tall, on and off the same width so the item
# stays put on a click) and their panel rows show them
check_menubar_icons() {
  local report bad="" expected
  report="$(hs_query menubar_icons)"
  for expected in "CAFFEINE=26.5x16 26.5x16" "CLAUDE=23x16 23x16" ICONROWS=2; do
    has_line "$report" "$expected" || bad="$bad [$expected]"
  done
  if [ -z "$bad" ]; then
    ok "menu bar icons drawn (core/icon.lua): caffeine molecule / moon, bell / muted bell, both in the panel"
  else
    fail "menu bar icons (core/icon.lua) wrong:$bad"
    detail "$report"
  fi
}

# Apps behind ⌃⌥⌘ keys: core ones plus those in config.local.lua; a missing one is just info
check_hammerspoon_apps() {
  local ids id
  ids="$(cat "$HS_CONFIG/modules/apps.lua" "$HS_CONFIG/config.local.lua" 2>/dev/null \
    | grep -v '^ *--' | grep -oE 'id = "[^"]+"' | cut -d'"' -f2 | sort -u)"
  for id in $ids; do
    if [ -z "$(mdfind "kMDItemCFBundleIdentifier == '$id'" 2>/dev/null | head -1)" ]; then
      info "app not installed on this Mac: $id (its ⌃⌥⌘ key shows a box)"
    fi
  done
}

# check_helper <path under modules/>: a helper binary, compiled by setup.sh from the
# Swift source next to it
check_helper() {
  local name=$1 bin="$HS_CONFIG/modules/$1"
  if [ -x "$bin" ] && [ "$bin" -nt "$bin.swift" ]; then
    ok "helper $name compiled and newer than its source"
  else
    fail "helper $name missing or older than its source: run setup.sh"
  fi
}

# The lock guard of the registry (core/shortcuts.lua): a guarded action does nothing
# while the screen is locked, runs otherwise, and no action stays no action
check_lock_guard() {
  local report bad="" expected
  report="$(hs_query lock_guard)"
  for expected in LOCKED_RUNS=0 UNLOCKED_RUNS=1 NOTHING=nil; do
    has_line "$report" "$expected" || bad="$bad $expected"
  done
  if [ -z "$bad" ]; then
    ok "shortcuts do nothing while the screen is locked (the registry's guard, core/shortcuts.lua)"
  else
    fail "lock guard (core/shortcuts.lua) wrong:$bad"
    detail "$report"
  fi
}

# The panel page as its window loads it (modules/panel.lua): every placeholder of
# panel.html is filled in, and both springs go past their end exactly once and rest on it
check_panel_motion() {
  local report bad="" expected
  report="$(hs_query panel_motion)"
  for expected in PLACEHOLDERS=0 "APPEAR=1 turn, ends at 1" "RESIZE=1 turn, ends at 1"; do
    has_line "$report" "$expected" || bad="$bad [$expected]"
  done
  if [ -z "$bad" ]; then
    ok "panel page: every placeholder filled in, the appear and resize springs dip once and settle"
  else
    fail "panel page (modules/panel.lua, modules/panel/panel.html) wrong:$bad"
    detail "$report"
  fi
}

# Programs in the background (core/program.lua), without running one: what counts as
# missing (also a file that is no program) and what an error box says about a failure
check_program() {
  local report bad="" expected
  report="$(hs_query program)"
  for expected in "MISSING=true true false" \
      "FAILURE=helper could not be started, helper exited with 4, no such color space"; do
    has_line "$report" "$expected" || bad="$bad [$expected]"
  done
  if [ -z "$bad" ]; then
    ok "helpers (core/program.lua): a file that is no program counts as missing, failures are worded for the error box"
  else
    fail "helpers (core/program.lua) wrong:$bad"
    detail "$report"
  fi
}

# The Bluetooth module (modules/bluetooth.lua) without touching a device: its key is
# registered and enabled, with a list that the panel's row carries too, and the list
# reads sample reports right, also ones of an unexpected shape. Last, the helper is
# asked for the devices' state the way the list asks: macOS kills it there unless
# Hammerspoon may use Bluetooth.
check_bluetooth() {
  local report bad="" expected
  report="$(hs_query bluetooth)"
  for expected in "KEYS=⌃⌥⌘ 8 (list)" PANELLISTS=1 REFRESH=5 ENABLED=true \
      "PARSED=alpha 11-22-33-44-55-66 nil false, Zeta aa-bb-cc-00-11-22 Headphones true" NODEVICES=0 ODDSHAPES=0 \
      "STATUS=Connected · 92 % = on, Connected · L 80 %  R 75 %  Case 60 % = on, Connected = on, Not connected = off, Disconnecting… = busy, Could not connect = error"; do
    has_line "$report" "$expected" || bad="$bad [$expected]"
  done
  if [ -z "$bad" ]; then
    ok "Bluetooth module: ⌃⌥⌘ 8 registered and on, its list reads sample reports (also without devices or of an odd shape)"
  else
    fail "Bluetooth module (modules/bluetooth.lua) wrong:$bad"
    detail "$report"
  fi

  case "$(value_of "$report" HELPER)" in
    "exit 0") ok "Bluetooth helper reads the devices when Hammerspoon starts it" ;;
    "") ;; # no helper: check_helper has failed already
    signal*|"exit 134") warn "Bluetooth list: Hammerspoon may not use Bluetooth, add it under System Settings → Privacy & Security → Bluetooth" ;;
    *) fail "Bluetooth helper fails when Hammerspoon starts it: $(value_of "$report" HELPER)" ;;
  esac
}

# The audio module (modules/audio.lua) without switching anything: its two keys are
# registered and enabled, and its helper runs when Hammerspoon starts it. Asked for
# what only the Bluetooth helper does, it refuses (exit 2, wrong usage): it holds no
# Bluetooth part, so it needs no Bluetooth permission.
check_audio() {
  local report bad="" expected
  report="$(hs_query audio)"
  for expected in "KEYS=⌃⌥⌘ 9, ⌃⌥⌘ 0" ENABLED=2; do
    has_line "$report" "$expected" || bad="$bad [$expected]"
  done
  if [ -z "$bad" ]; then
    ok "audio module: ⌃⌥⌘ 9 / 0 registered and on"
  else
    fail "audio module (modules/audio.lua) wrong:$bad"
    detail "$report"
  fi

  case "$(value_of "$report" HELPER)" in
    "exit 2") ok "audio helper runs when Hammerspoon starts it and holds no Bluetooth part" ;;
    "") ;; # no helper: check_helper has failed already
    *) fail "audio helper should refuse a Bluetooth command with exit 2: $(value_of "$report" HELPER) (run setup.sh)" ;;
  esac
}

check_hammerspoon() {
  check "Hammerspoon.app installed" test -d /Applications/Hammerspoon.app
  local helper
  for helper in $(helpers); do
    check_helper "$helper"
  done

  local config_path
  config_path="$(defaults read org.hammerspoon.Hammerspoon MJConfigFile 2>/dev/null)"
  if [ "$config_path" = "~/.config/hammerspoon/init.lua" ]; then
    ok "config location: $config_path"
  else
    fail "MJConfigFile is '${config_path:-unset}', expected ~/.config/hammerspoon/init.lua"
  fi

  if ! pgrep -xq Hammerspoon; then
    fail "Hammerspoon is not running"
    return
  fi
  ok "Hammerspoon is running"

  local report rc
  report="$(hammerspoon_report)"
  rc=$?
  if ! printf '%s\n' "$report" | grep -q '^DIR='; then
    fail "hs CLI can't reach Hammerspoon (hs.ipc, exit $rc):"
    detail "$report"
    return
  fi
  check_hammerspoon_report "$report"
  check_window_steps
  check_focused_window
  check_lock_guard
  check_menubar_icons
  check_panel_motion
  check_program
  check_bluetooth
  check_audio
  check_hammerspoon_apps
}
