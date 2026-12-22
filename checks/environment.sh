# Health check, section "Environment": env.sh, and zsh as Claude Code's shell and fallback.

NODE_INSTALLED=0 # Node comes from nvm (`nvm install --lts`), maybe not yet on a new Mac

check_environment() {
  local envsh="$CONFIG/shell/env.sh"
  check "env.sh is valid POSIX sh" sh -n "$envsh"
  check "env.sh is idempotent (sourcing twice gives the same PATH)" \
    env -i HOME="$HOME" USER="$USER" sh -c '. "$1"; a=$PATH; . "$1"; [ "$a" = "$PATH" ]' sh "$envsh"

  ls "$HOME/.nvm/versions/node/"v* >/dev/null 2>&1 && NODE_INSTALLED=1
  [ $NODE_INSTALLED -eq 1 ] || warn "no Node via nvm yet: nvm install --lts (Node checks below are skipped)"

  check_env_sh_tool_folders
  check_zsh_environment
  check_zsh_fallback
}

# env.sh's PATH for a home folder with no tools installed, one folder per line
env_sh_path_without_tools() {
  env -i HOME="$TMP/no-tools" sh -c '. "$1"; printf "%s\n" "$PATH" | tr : "\n"' \
    sh "$CONFIG/shell/env.sh"
}

# fish hands env.sh's PATH on to its child shells (tmux panes): a tool installed later
# must already be on it
check_env_sh_tool_folders() {
  local path_lines bad="" folder
  path_lines="$(env_sh_path_without_tools)"
  for folder in .pyenv/shims .cargo/bin go/bin .local/bin .docker/bin; do
    has_line "$path_lines" "$TMP/no-tools/$folder" || bad="$bad ~/$folder"
  done
  if [ -z "$bad" ]; then
    ok "env.sh puts tool folders on PATH before they exist (fish's saved PATH stays valid)"
  else
    fail "env.sh leaves out tool folders that don't exist yet:$bad"
  fi
}

# Claude Code's Bash tool runs a non-interactive zsh; its environment comes from .zshenv alone
check_zsh_environment() {
  local out bad="" c
  out="$(fresh_zsh -c '
    echo "EDITOR=$EDITOR"
    echo "MRA=$npm_config_min_release_age"
    echo "GOTOOLCHAIN=$GOTOOLCHAIN"
    echo "GOPRIVATE=$GOPRIVATE"
    for c in node npm pyenv nvim brew; do echo "$c=$(command -v $c)"; done
  ' 2>&1)"
  has_line "$out" 'EDITOR=nvim' || bad="$bad EDITOR"
  has_line "$out" 'MRA=7' || bad="$bad npm_config_min_release_age"
  has_line "$out" 'GOTOOLCHAIN=local' || bad="$bad GOTOOLCHAIN"
  printf '%s\n' "$out" | grep -q '^GOPRIVATE=github\.com/' || bad="$bad GOPRIVATE"
  for c in pyenv nvim brew; do
    printf '%s\n' "$out" | grep -qE "^$c=/" || bad="$bad $c"
  done
  if [ $NODE_INSTALLED -eq 1 ]; then
    for c in node npm; do
      printf '%s\n' "$out" | grep -qE "^$c=/" || bad="$bad $c"
    done
    printf '%s\n' "$out" | grep -qE '^node=.*/\.nvm/versions/node/' || bad="$bad node-not-from-nvm"
  fi
  if [ -z "$bad" ]; then
    ok "zsh (Claude Code's shell) gets the full environment"
  else
    fail "zsh environment incomplete:$bad"
    detail "$out"
  fi
}

# The interactive zsh with its cache in the temp dir: it reports its history file and
# leaves its errors in zsh.err
zsh_fallback_report() {
  XDG_CACHE_HOME="$TMP/cache" TERM=xterm-256color \
    /bin/zsh -i -c 'print -r -- "HISTFILE=${HISTFILE-none}"' 2>"$TMP/zsh.err"
}

check_zsh_fallback() {
  local report errors
  report="$(zsh_fallback_report)"
  errors="$(cat "$TMP/zsh.err")"
  if [ -z "$errors" ]; then
    ok "zsh fallback (.zshrc) starts without errors"
  else
    fail "zsh -i prints errors:"
    detail "$errors"
  fi
  check "zsh fallback keeps no history file (macOS would write ~/.zsh_history)" has_line "$report" HISTFILE=none
  check "zsh fallback saves its completion cache (compinit dump)" test -s "$TMP/cache/zsh/zcompdump"
}
