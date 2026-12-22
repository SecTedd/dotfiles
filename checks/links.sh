# Health check, section "Links": stow's links into ~, and old config locations.

# Files in ~ that must resolve into the repo (the folders come from linked_folders)
LINKED_FILES=".claude/settings.json .claude/CLAUDE.md
  .claude/claude-announce.sh .claude/claude-fleet.sh .claude/claude-menu.sh
  .claude/claude-guard.sh .claude/guard-ask .claude/guard-deny
  .claude/claude-readonly.sh .claude/readonly-allow .claude/readonly-deny
  .claude/statusline-command.sh .zshenv .zprofile .zshrc .ssh/config"

# Old config locations that programs would read instead of (or in addition to) the repo
OLD_LOCATIONS=".tmux.conf .hammerspoon .gitconfig .p10k.zsh .config/tmux/plugins
  Library/Application Support/lazygit/config.yml
  Library/Application Support/com.mitchellh.ghostty/config"

check_stow() {
  local problems
  problems="$(cd "$DOT" && stow --simulate --verbose=1 --target="$HOME" . 2>&1 \
    | grep -v 'simulation mode' | grep -v '^$')"
  if [ -z "$problems" ]; then
    ok "stow: all links in place, no conflicts"
  else
    fail "stow reports missing links or conflicts:"
    detail "$problems"
  fi
}

check_linked_paths() {
  local bad="" p real
  for p in $(linked_folders) $LINKED_FILES; do
    real="$(cd "$HOME" && realpath "$p" 2>/dev/null)"
    case "$real" in
      "$DOT"/*) ;;
      *) bad="$bad ~/$p" ;;
    esac
  done
  if [ -z "$bad" ]; then
    ok "key paths resolve into the repo"
  else
    fail "not linked into the repo:$bad"
  fi
}

check_old_locations() {
  local old
  while IFS= read -r old; do
    old="$(printf '%s' "$old" | sed 's/^ *//')"
    [ -n "$old" ] || continue
    [ -e "$HOME/$old" ] && warn "old config location still exists: ~/$old"
  done <<EOF
$OLD_LOCATIONS
EOF
}

check_links() {
  check_stow
  check_linked_paths
  check_old_locations
}
