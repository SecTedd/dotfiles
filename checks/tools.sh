# Health check, section "Other tools": lazygit, yazi, bat, Ghostty and the rest.

# The pane's screen without its last line, where an app shows passing messages
screen_of() { tp capture-pane -p -t "$1" | sed '$d'; }

# Waits up to 10 s for the pane to show the text: the app in it is up
pane_shows() {
  local pane=$1 text=$2 i
  for i in $(seq 1 100); do
    tp capture-pane -p -t "$pane" | grep -qF -- "$text" && sleep 0.5 && return 0
    sleep 0.1
  done
  return 1
}

# Types the key into the pane and prints the screen once it has changed (up to 3 s) and settled
screen_after() {
  local pane=$1 key=$2 before i
  before="$(screen_of "$pane")"
  tp send-keys -t "$pane" -l "$key"
  for i in $(seq 1 30); do
    [ "$(screen_of "$pane")" = "$before" ] || break
    sleep 0.1
  done
  sleep 0.3
  screen_of "$pane"
}

# umlauts_act_alike <pane> <there> <back> <umlaut there> <umlaut back>: the real keys change
# the screen and lead back, and the umlaut keys show the very same two screens
umlauts_act_alike() {
  local pane=$1 start there back umlaut_there umlaut_back
  start="$(screen_of "$pane")"
  there="$(screen_after "$pane" "$2")"
  back="$(screen_after "$pane" "$3")"
  umlaut_there="$(screen_after "$pane" "$4")"
  umlaut_back="$(screen_after "$pane" "$5")"
  [ "$there" != "$start" ] && [ "$back" = "$start" ] && [ "$umlaut_there" = "$there" ] && [ "$umlaut_back" = "$start" ]
}

# lazygit with the real config on a scratch repo in a pane of the throwaway server (its state file
# and a config that silences the first-start popup live in the temp dir): ö ä must switch the
# tabs of the files panel and Ö Ä the context of the diff, as [ ] and { } do
check_lazygit_umlaut_keys() {
  local repo="$TMP/keys-repo" pane
  mkdir -p "$repo" "$TMP/lazygit"
  printf 'disableStartupPopups: true\nupdate:\n  method: never\n' > "$TMP/lazygit/quiet.yml"
  git -C "$repo" init -q
  seq 1 40 > "$repo/numbers.txt"
  git -C "$repo" add numbers.txt
  seq 1 40 | sed 's/^20$/twenty/' > "$repo/numbers.txt"
  pane="$(tp new-window -d -t probe -P -F '#{pane_id}' "env LC_ALL=en_US.UTF-8 CONFIG_DIR='$TMP/lazygit' \
    lazygit --use-config-file='$CONFIG/lazygit/config.yml,$TMP/lazygit/quiet.yml' --path '$repo'")"
  if pane_shows "$pane" numbers.txt && umlauts_act_alike "$pane" ']' '[' 'ä' 'ö' \
      && umlauts_act_alike "$pane" '}' '{' 'Ä' 'Ö'; then
    ok "lazygit: ö ä switch tabs and Ö Ä change the diff context, as [ ] { } do"
  else
    fail "lazygit umlaut keys (keybinding in .config/lazygit/config.yml) self-test, last screen:"
    detail "$(tp capture-pane -p -t "$pane")"
  fi
  tp kill-pane -t "$pane"
}

# yazi with the real config on a scratch folder, two tabs in different folders: ö ä must switch
# between the tabs and Ö Ä swap them, as [ ] and { } do
check_yazi_umlaut_keys() {
  local tree="$TMP/keys-tree" pane
  mkdir -p "$tree/one"
  touch "$tree/one/inside.txt"
  pane="$(tp new-window -d -t probe -P -F '#{pane_id}' "env LC_ALL=en_US.UTF-8 YAZI_CONFIG_HOME='$CONFIG/yazi' \
    XDG_STATE_HOME='$TMP/state' yazi '$tree'")"
  if pane_shows "$pane" inside.txt && screen_after "$pane" tt >/dev/null && screen_after "$pane" l >/dev/null \
      && umlauts_act_alike "$pane" '[' ']' 'ö' 'ä' && umlauts_act_alike "$pane" '{' '}' 'Ö' 'Ä'; then
    ok "yazi: ö ä switch tabs and Ö Ä swap them, as [ ] { } do"
  else
    fail "yazi umlaut keys (.config/yazi/keymap.toml) self-test, last screen:"
    detail "$(tp capture-pane -p -t "$pane")"
  fi
  tp kill-pane -t "$pane"
}

check_tools() {
  local ghostty_errors
  if ghostty_errors="$(with_timeout 15 /Applications/Ghostty.app/Contents/MacOS/ghostty +validate-config \
    --config-file="$CONFIG/ghostty/config.ghostty" 2>&1)"; then
    ok "Ghostty config valid"
  else
    fail "Ghostty config errors:"
    detail "$ghostty_errors"
  fi

  local csi_keys
  csi_keys="$(grep -c '^keybind = .*=csi:27;' "$CONFIG/ghostty/config.ghostty")"
  if [ "$csi_keys" -eq 11 ] && grep -q '^window-padding-balance = true' "$CONFIG/ghostty/config.ghostty" \
      && grep -q '^macos-titlebar-style = hidden' "$CONFIG/ghostty/config.ghostty"; then
    ok "Ghostty sends Ctrl-Tab, Ctrl-Shift-Tab and ⌘1-9 to tmux, grid padding balanced, no title bar"
  else
    fail "Ghostty config: expected 11 csi keybinds (found $csi_keys), window-padding-balance = true and macos-titlebar-style = hidden"
  fi

  if [ "$(bat --config-file)" = "$CONFIG/bat/config" ] && bat --list-themes 2>/dev/null | grep -q 'Catppuccin Mocha'; then
    ok "bat: config + Catppuccin Mocha theme"
  else
    fail "bat config/theme"
  fi

  local lazygit_dir
  lazygit_dir="$(lazygit --print-config-dir 2>/dev/null)"
  if [ "$lazygit_dir" = "$CONFIG/lazygit" ]; then
    ok "lazygit reads ~/.config/lazygit"
  else
    fail "lazygit config dir is $lazygit_dir"
  fi
  check_lazygit_umlaut_keys

  local flavor
  flavor="$(sed -n 's/^dark *= *"\(.*\)"/\1/p' "$CONFIG/yazi/theme.toml" | head -1)"
  if [ -n "$flavor" ] && [ -d "$CONFIG/yazi/flavors/$flavor.yazi" ]; then
    ok "yazi flavor '$flavor' installed"
  else
    fail "yazi flavor '${flavor:-?}' missing (ya pkg install)"
  fi
  check_yazi_umlaut_keys

  if [ -d "$HOME/.local/share/omf" ]; then
    ok "Oh My Fish installed"
  else
    fail "Oh My Fish missing"
  fi

  check "pyenv works" pyenv --version
}
