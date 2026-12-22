# Health check, section "Packages": the Brewfile, the commands on PATH, nvm, the font.

EXPECTED_COMMANDS="fish stow tmux nvim tree-sitter lazygit delta mergiraf bat eza fd fzf rg zoxide
  yazi ya ffmpeg magick pdftoppm resvg 7zz pyenv go jq git hs"

check_brewfile() {
  local bundle missing
  if bundle="$(brew bundle check --verbose --no-upgrade --file "$DOT/Brewfile" 2>&1)"; then
    ok "everything in the Brewfile is installed"
    return
  fi
  missing="$(printf '%s\n' "$bundle" | grep -E 'needs to be installed|not installed')"
  local others_missing
  others_missing="$(printf '%s\n' "$missing" | grep -vc 'font-roboto-mono-nerd-font')"
  if [ "$others_missing" -eq 0 ] && font_files_present; then
    warn "RobotoMono Nerd Font installed by hand, not via the Homebrew cask (icons work; setup.sh stops until those files are removed)"
  else
    fail "Brewfile packages missing:"
    detail "$missing"
  fi
}

check_commands() {
  local missing="" c
  for c in $EXPECTED_COMMANDS; do
    has "$c" || missing="$missing $c"
  done
  if [ -z "$missing" ]; then
    ok "all commands on PATH ($(count_words "$EXPECTED_COMMANDS"))"
  else
    fail "commands not found:$missing"
  fi
}

check_font() {
  if font_files_present || brew list --cask font-roboto-mono-nerd-font >/dev/null 2>&1; then
    ok "RobotoMono Nerd Font installed"
  else
    fail "RobotoMono Nerd Font missing (icons won't render)"
  fi
}

check_packages() {
  check_brewfile
  check_commands
  check "nvm installed (nvm.sh)" test -s "$(brew --prefix nvm 2>/dev/null)/nvm.sh"
  check_font
}
