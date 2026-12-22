# Health check, section "fish": syntax, an interactive login session, the PATH of a
# pane's fish, the prompt.

FISH_TOOLS="pyenv zoxide fzf eza bat fd nvim tmux lazygit yazi"
FISH_FUNCTIONS="z zi y gdf __va_expand fenv nvm pyenv claude ask fish_user_key_bindings"
FISH_ABBREVIATIONS="va gr cr cu nrd rl"

check_fish_syntax() {
  local bad="" f
  for f in $(find "$CONFIG/fish" "$CONFIG/omf" -name '*.fish' -not -path '*/omf/pkg/*'); do
    "$FISH" -n "$f" 2>/dev/null || bad="$bad $f"
  done
  if [ -z "$bad" ]; then
    ok "fish files parse"
  else
    fail "fish syntax errors:$bad"
  fi
}

# One interactive login fish, asked about its environment, tools, functions and bindings
# (-c draws no prompt and skips the key binding setup, so both are loaded like a real session)
fish_session_report() {
  fresh_fish -l -i -c '
    echo "PROMPT="(functions --details fish_prompt)
    functions -q fish_user_key_bindings; and fish_user_key_bindings
    echo "EDITOR=$EDITOR"
    echo "XDG=$XDG_CONFIG_HOME"
    echo "MRA=$npm_config_min_release_age"
    echo "FZFH=$FZF_TMUX_HEIGHT"
    echo "TRANSIENT=$fish_transient_prompt"
    echo "REFLOW=$fish_handle_reflow"
    echo "VENVPROMPT=$VIRTUAL_ENV_DISABLE_PROMPT"
    echo "THEME=$fish_color_command"
    echo "NODE="(command -s node)
    for c in '"$FISH_TOOLS"'
      command -q $c; and echo "CMD=$c"
    end
    for f in '"$FISH_FUNCTIONS"' fzf_key_bindings
      functions -q $f; and echo "FUNC=$f"
    end
    for a in '"$FISH_ABBREVIATIONS"'
      abbr -q $a; and echo "ABBR=$a"
    end
    bind ctrl-r 2>/dev/null | string match -q "*fzf*"; and echo "BIND=ctrl-r"
    bind ctrl-x 2>/dev/null | string match -q "*fish_clipboard_copy*"; and echo "BIND=ctrl-x"
    type -q ls; and functions ls | string match -q "*eza*"; and echo "ALIAS=ls"
    command -q uv; and complete -C "uv " | string match -q "sync*"; and echo "COMPLETE=uv"
    command -q uvx; and complete -C "uvx --" | string match -q -- "--from*"; and echo "COMPLETE=uvx"
  ' 2>"$TMP/fish.err"
}

check_fish_session() {
  local started finished report errors startup
  started="$(now_seconds)"
  report="$(fish_session_report)"
  finished="$(now_seconds)"

  errors="$(cat "$TMP/fish.err")"
  if [ -z "$errors" ]; then
    ok "interactive login fish starts without errors"
  else
    fail "fish prints errors on start:"
    detail "$errors"
  fi

  startup="$(echo "$finished - $started" | bc)"
  if [ "$(echo "$startup < 0.5" | bc)" -eq 1 ]; then
    ok "fish startup ${startup}s"
  else
    warn "fish startup slow: ${startup}s"
  fi

  local bad="" expected c f a
  for expected in EDITOR=nvim "XDG=$CONFIG" MRA=7 FZFH=100% TRANSIENT=1 REFLOW=0 VENVPROMPT=1 THEME=89b4fa; do
    has_line "$report" "$expected" || bad="$bad $expected"
  done
  for a in $FISH_ABBREVIATIONS; do has_line "$report" "ABBR=$a" || bad="$bad ABBR=$a"; done
  for expected in BIND=ctrl-r BIND=ctrl-x ALIAS=ls; do
    has_line "$report" "$expected" || bad="$bad $expected"
  done
  for c in $FISH_TOOLS; do has_line "$report" "CMD=$c" || bad="$bad cmd:$c"; done
  for f in $FISH_FUNCTIONS; do has_line "$report" "FUNC=$f" || bad="$bad func:$f"; done
  if [ $NODE_INSTALLED -eq 1 ]; then
    printf '%s\n' "$report" | grep -qE '^NODE=.*/\.nvm/versions/node/' || bad="$bad node-not-from-nvm"
  fi
  printf '%s\n' "$report" | grep -q 'PROMPT=.*catppuccin-lean' || bad="$bad prompt-not-catppuccin-lean"
  for c in uv uvx; do
    has "$c" && { has_line "$report" "COMPLETE=$c" || bad="$bad completions:$c"; }
  done
  if [ -z "$bad" ]; then
    ok "fish environment, tools, functions, abbreviations, key bindings, completions"
  else
    fail "fish setup incomplete:$bad"
  fi
}

# Like a tmux pane: a login fish started from a fish that loaded env.sh; its PATH, one per line
fish_login_child_path() {
  fresh_fish -c 'fish -l -c "string join \n \$PATH"' 2>&1
}

# Whichever comes first in the PATH lines: Homebrew's bin folder or the system's
first_bin_folder() { printf '%s\n' "$1" | grep -m1 -xE '/opt/homebrew/bin|/usr/bin'; }

# fish's macOS login startup puts /etc/paths in front; config.fish restores env.sh's order
check_fish_login_child_path() {
  local path_lines
  path_lines="$(fish_login_child_path)"
  if [ "$(first_bin_folder "$path_lines")" = /opt/homebrew/bin ]; then
    ok "a login fish started from fish (tmux pane) keeps env.sh's PATH order"
  else
    fail "a login fish started from fish (tmux pane) puts the system folders before Homebrew:"
    detail "$path_lines"
  fi
}

# A temp git repo with a package.json and a .venv, to render the prompt in (git uses it too)
make_sample_project() {
  mkdir -p "$TMP/proj/.venv/bin"
  : >"$TMP/proj/.venv/bin/activate.fish"
  : >"$TMP/proj/package.json"
  git -C "$TMP/proj" init -q 2>/dev/null
}

# The prompt rendered after a failed command, colors stripped, plus the va abbreviation
fish_prompt_report() {
  (cd "$TMP/proj" && TERM=xterm-256color "$FISH" --no-config -c '
    source ~/.config/omf/themes/catppuccin-lean/fish_prompt.fish
    set COLUMNS 120
    false; set -l p (fish_prompt)
    echo "W="(string length --visible -- $p[1])
    echo "LINE1="(string replace -ra "\e\[[0-9;]*m" "" -- $p[1])
    echo "LINE2="(string replace -ra "\e\[[0-9;]*m" "" -- $p[2])
    false; echo "FINAL="(string replace -ra "\e\[[0-9;]*m" "" -- (fish_prompt --final-rendering))
    source ~/.config/fish/functions/__va_expand.fish
    cd sub 2>/dev/null; echo "VA="(__va_expand)
  ' 2>&1)
}

check_fish_prompt() {
  make_sample_project
  local report bad=""
  report="$(fish_prompt_report)"
  has_line "$report" 'W=119' || bad="$bad width"
  printf '%s\n' "$report" | grep -q '^LINE1= ' || bad="$bad left-padding"
  printf '%s\n' "$report" | grep -qE '^LINE1=.*✘1' || bad="$bad exit-code"
  if [ $NODE_INSTALLED -eq 1 ]; then
    printf '%s\n' "$report" | grep -qE '^LINE1=.*v[0-9]+\.[0-9]+\.[0-9]+' || bad="$bad node-version"
  fi
  has_line "$report" 'LINE2= ❯ ' || bad="$bad line2"
  has_line "$report" 'FINAL= ❯ ' || bad="$bad transient"
  has_line "$report" "VA=source $TMP/proj/.venv/bin/activate.fish" || bad="$bad va"
  printf '%s\n' "$report" | grep -qiE 'error|tried to modify' && bad="$bad errors"
  if [ -z "$bad" ]; then
    ok "prompt renders (padding, width, ✘ code, Node, transient) and va expands"
  else
    fail "prompt problems:$bad"
    detail "$report"
  fi
}

check_fish() {
  check_fish_syntax
  check_fish_session
  check_fish_login_child_path
  check_fish_prompt
}
