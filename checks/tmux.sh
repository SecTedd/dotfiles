# Health check, section "tmux": plugins, notes on the bindings, the settings on a
# throwaway server (health-check.sh owns it: PROBE), the running server's environment.

TMUX_CONF="$CONFIG/tmux/tmux.conf"

TMUX_PLUGINS="tpm tmux"
TMUX_PANE_KEYS="C-h C-j C-k C-l"
TMUX_OUR_PREFIX_KEYS="A BSpace M R a v _ - < >"
TMUX_WINDOW_KEYS="C-Tab C-BTab C-1 C-2 C-3 C-4 C-5 C-6 C-7 C-8 C-9"
FADE=$'\xee\x83\x86'          # U+E0C6, the pixel fade of the tabs and the capsule
TERMINAL_ICON=$'\xee\x9e\x95' # U+E795
CLOCK_ICON=$'\xef\x80\x97'    # U+F017
APPLE_ICON=$'\xef\x85\xb9'    # U+F179, the first glyph of the fish prompt

# the throwaway server
tp() { tmux -L "$PROBE" "$@" 2>/dev/null; }

catppuccin_tag() { sed -n "s/.*@plugin 'catppuccin\/tmux#\([^']*\)'.*/\1/p" "$TMUX_CONF"; }

catppuccin_installed_tag() {
  git -C "$HOME/.tmux/plugins/tmux" tag --points-at HEAD 2>/dev/null | version_tags | head -1
}

check_tmux_plugins() {
  local p
  for p in $TMUX_PLUGINS; do
    [ -d "$HOME/.tmux/plugins/$p" ] || fail "tmux plugin missing: ~/.tmux/plugins/$p (run setup.sh)"
  done
}

# Every binding needs a `-N "note"`: the shortcut panel (Hammerspoon) reads them
check_tmux_notes() {
  local without_note count
  without_note="$(grep -E '^[[:space:]]*bind(-key)?[[:space:]]' "$TMUX_CONF" | grep -vE '[[:space:]]-N[[:space:]]')"
  count="$(grep -cE '^[[:space:]]*bind(-key)?[[:space:]]' "$TMUX_CONF")"
  if [ -z "$without_note" ]; then
    ok "all $count key bindings in tmux.conf carry -N notes (shortcut panel)"
  else
    fail "tmux.conf bindings without -N note:"
    detail "$without_note"
  fi
}

check_catppuccin_version() {
  local want
  want="$(catppuccin_tag)"
  if git -C "$HOME/.tmux/plugins/tmux" tag --points-at HEAD 2>/dev/null | grep -qx "$want"; then
    ok "plugins installed, catppuccin at $want"
  else
    fail "catppuccin is not at $want (tmux.conf); installed: $(catppuccin_installed_tag)"
  fi
}

# What the loaded config must look like on the test server
check_tmux_settings() {
  local bad="" k
  [ "$(tp show-environment -g TMUX_PLUGIN_MANAGER_PATH)" = "TMUX_PLUGIN_MANAGER_PATH=$HOME/.tmux/plugins/" ] || bad="$bad plugin-path"
  [ "$(tp show -gv prefix)" = "C-Space" ] || bad="$bad prefix"
  [ "$(tp show -gv @catppuccin_flavor)" = "mocha" ] || bad="$bad catppuccin-options"
  tp show -gv window-status-current-format | grep -q 'thm_mauve' || bad="$bad catppuccin-not-loaded"
  [ "$(tp show -gv window-status-current-style)" = "default" ] || bad="$bad tab-underline"
  [ "$(tp show -gv theme)" = "terminal" ] || bad="$bad theme"
  tp show -gv menu-style | grep -q '^bg=#' || bad="$bad menu-style"
  [ "$(tp show -gv @catppuccin_window_status_style)" = "custom" ] || bad="$bad tab-style"
  tp show -gv window-status-format | grep -qF ",reverse]$FADE#[none,fg=" || bad="$bad tab-fade-in"
  tp show -gv window-status-format | grep -qF "]#I #[" || bad="$bad tab-number"
  tp show -gv window-status-format | grep -qF "$FADE#[none]" || bad="$bad tab-fade-out"
  [ "$(tp show -gv window-status-separator)" = "" ] || bad="$bad tabs-touch"
  tp show -gv window-status-format | grep -q 'dotted-underscore' || bad="$bad zoom-dots"
  tp show -gv status-right | grep -q "claude-fleet.sh '#{client_width}'" || bad="$bad fleet"
  tp list-keys -T root MouseDown1Status | grep -q 'mouse_status_range' || bad="$bad fleet-click"
  tp show -gv status-right | grep -qF "$FADE" || bad="$bad capsule-fade"
  tp show -gv @catppuccin_status_session | grep -qF "#[reverse]$FADE#[none]" || bad="$bad capsule-fade-in"
  tp show -gv @catppuccin_status_session | grep -qF "]$TERMINAL_ICON #[" || bad="$bad session-icon"
  tp show -gv @catppuccin_status_date_time | grep -qF "]$CLOCK_ICON #[" || bad="$bad clock-icon"
  tp display-message -p -t probe '#{E:@catppuccin_status_session}' | grep -q '#{' && bad="$bad capsule-unexpanded"
  tp show-hooks -gw | grep -q '@claude_peer' || bad="$bad prompt-peer-hooks"
  for k in $TMUX_PANE_KEYS; do
    tp list-keys -T root "$k" | grep -q 'select-pane' || bad="$bad pane-key:$k"
  done
  for k in $TMUX_WINDOW_KEYS; do
    tp list-keys -T root "$k" >/dev/null || bad="$bad window-key:$k"
  done
  for k in $TMUX_OUR_PREFIX_KEYS; do
    tp list-keys -T prefix "$k" >/dev/null || bad="$bad key:$k"
  done
  if [ -z "$bad" ]; then
    ok "plugin path, prefix, Catppuccin, tabs and capsule fading in and out, zoom dots, fleet click, window, pane, split and Claude keys, hooks, theme, menu"
  else
    fail "tmux setup wrong:$bad"
  fi
}

# Sourcing the config again (prefix + r) must not append the same entries twice
appended_settings() {
  tp show -s terminal-features
  tp show -g update-environment
  tp show-hooks -gw
}

check_tmux_reload() {
  local before after
  before="$(appended_settings)"
  tp set -g @catppuccin_window_current_left_separator stale # the theme copies this one only when unset
  tp source-file "$TMUX_CONF"
  tp source-file "$TMUX_CONF"
  after="$(appended_settings)"
  if [ "$before" != "$after" ]; then
    fail "reload duplicates terminal-features, update-environment or hooks"
  elif tp show -gv window-status-current-format | grep -q 'stale'; then
    fail "reload keeps the current tab's old separators (set them explicitly in tmux.conf)"
  else
    ok "reload (prefix + r) adds no duplicates and renews the current tab's separators"
  fi
}

# A throwaway server with its own socket, never your running one; it stays up for
# the read-only self-test and cleanup kills it
check_tmux_test_server() {
  local start_errors parse_errors
  start_errors="$(tmux -L "$PROBE" -f "$TMUX_CONF" new-session -d -s probe -x 200 -y 50 'sleep 120' 2>&1)"
  sleep 1
  if [ -n "$start_errors" ]; then
    fail "tmux config errors:"
    detail "$start_errors"
  elif ! tmux -L "$PROBE" has-session 2>/dev/null; then
    fail "tmux test server did not start"
  else
    parse_errors="$(tp source-file -n "$TMUX_CONF" 2>&1)"
    if [ -z "$parse_errors" ]; then
      ok "tmux.conf loads without errors"
    else
      fail "tmux.conf parse errors:"
      detail "$parse_errors"
    fi
    check_tmux_settings
    check_tmux_reload
    check_fish_prompt_resize
  fi
}

# The fish prompt must survive a narrower window without leaving copies of its
# first line behind: tmux re-wraps the screen itself, and fish repaints on a
# resize unless config.fish tells it not to
check_fish_prompt_resize() {
  local pane i heads
  pane="$(tp new-window -d -t probe -P -F '#{pane_id}' "$FISH")"
  for i in $(seq 1 50); do
    tp capture-pane -p -t "$pane" | grep -q '❯' && break
    sleep 0.1
  done
  tp resize-window -t "$pane" -x 120
  sleep 0.5
  heads="$(tp capture-pane -p -S - -t "$pane" | grep -c "$APPLE_ICON")"
  if [ "$heads" -eq 1 ]; then
    ok "fish prompt survives a narrower window without copies of itself"
  else
    fail "fish prompt: $heads first lines on the screen after a resize (fish_handle_reflow 0 in config.fish?)"
  fi
  tp kill-window -t "$pane"
}

running_tmux_has_current_config() {
  [ "$(tmux show-environment -g TMUX_PLUGIN_MANAGER_PATH 2>/dev/null)" = "TMUX_PLUGIN_MANAGER_PATH=$HOME/.tmux/plugins/" ] &&
    [ "$(tmux show -gv window-status-current-style 2>/dev/null)" = "default" ] &&
    [ "$(tmux show -gv theme 2>/dev/null)" = "terminal" ]
}

# New panes inherit the server's PATH. Entries that a fresh login shell doesn't produce
# (except an app's own bin, e.g. Ghostty's) are leftovers from the shell the server was
# started in, typically from an older env.sh
check_running_tmux_path() {
  local stale
  fresh_fish -l -c 'string join \n -- $PATH' >"$TMP/fresh-path" 2>/dev/null
  stale="$(tmux show-environment -g PATH 2>/dev/null | cut -d= -f2- | tr ':' '\n' \
    | grep -v '\.app/' | grep -vxF -f "$TMP/fresh-path")"
  if [ -z "$stale" ]; then
    ok "running tmux server's PATH matches a fresh shell"
  else
    warn "running tmux server's environment is stale (PATH entries a fresh shell doesn't have): tmux kill-server, then start tmux from a new terminal window"
    detail "$stale"
  fi
}

# Your running tmux, if any: was it started with the current config?
check_running_tmux() {
  tmux has-session 2>/dev/null || return 0
  if running_tmux_has_current_config; then
    ok "running tmux server uses the current config"
  else
    warn "running tmux server has an older config: prefix + r, or restart tmux"
  fi
  check_running_tmux_path
}

check_tmux() {
  check_tmux_plugins
  check_tmux_notes
  check "window-menu.sh (Ctrl-Shift-Tab) parses" bash -n "$CONFIG/tmux/window-menu.sh"
  check_catppuccin_version
  check_tmux_test_server
  check_running_tmux
}
