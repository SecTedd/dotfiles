#!/usr/bin/env bash
# health-check.sh: checks that this dotfiles setup is installed and working.
#
#   bash ~/dotfiles/health-check.sh            all offline checks
#   bash ~/dotfiles/health-check.sh --online   also tests the SSH login to every host
#                                              configured in ~/.ssh/config.local
#   bash ~/dotfiles/health-check.sh --verbose  also prints every passed check (by default
#                                              only warnings, failures and notes)
#
# Read-only: it never changes config, packages or running programs. The only
# things it creates are a temp dir (removed on exit) and a separate throwaway
# tmux server (own socket, killed on exit). nvim runs headless with plugin
# installs, update checks and Mason disabled, and its state/cache redirected
# to the temp dir. At the end it verifies that no file in the repo changed.
#
# Layout: this file reads the options, owns the temp dir and the throwaway tmux server
# and runs the sections. A section is a file in checks/: its settings on top, then small
# check_* functions; the one named after the file runs them. checks/lib.sh is what the
# sections share. What Hammerspoon is asked are Lua files in checks/hammerspoon/, the
# sample commands for Claude Code's guard and read-only mode are tables in checks/claude/.
# A new section: checks/<name>.sh with a function check_<name>, and a line in SECTIONS.
# Written for macOS's /bin/bash 3.2.

set -u

DOT="$(cd "$(dirname "$0")" && pwd -P)"
. "$DOT/lib/common.sh"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ENV_HINTS=1

ONLINE=0
for option in "$@"; do
  case $option in
    --online) ONLINE=1 ;;
    --verbose) VERBOSE=1 ;;
    *) printf 'unknown option: %s (--online, --verbose)\n' "$option"; exit 2 ;;
  esac
done

TMP="$(mktemp -d)" || no_temp_dir
PROBE="healthcheck-$$" # socket name of the throwaway tmux server
PROBE_SOCKET="${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$PROBE"

cleanup() {
  tmux -L "$PROBE" kill-server >/dev/null 2>&1
  rm -f "${PROBE_SOCKET:?}" # tmux leaves its socket file behind
  rm -rf "${TMP:?}"
}
trap cleanup EXIT

# "<file in checks/>|<heading>", in the order they run
SECTIONS=(
  "system|System"
  "macos|macOS preferences (macos.sh)"
  "packages|Packages (Brewfile)"
  "links|Links (stow)"
  "repo|Repo (secrets, ignores)"
  "environment|Environment (env.sh, zsh)"
  "fish|fish"
  "tmux|tmux"
  "neovim|Neovim"
  "hammerspoon|Hammerspoon"
  "claude|Claude Code integration"
  "git|git"
  "tools|Other tools"
  "ssh|SSH"
)

. "$DOT/checks/lib.sh"
for listed in "${SECTIONS[@]}"; do
  . "$DOT/checks/${listed%%|*}.sh"
done

check_readonly() {
  if [ "$(fingerprint)" = "$BEFORE" ]; then
    ok "no file in the repo changed during this check"
  else
    fail "files in the repo changed during the check!"
  fi
}

run_sections() {
  local listed
  for listed in "${SECTIONS[@]}"; do
    section "${listed#*|}"
    "check_${listed%%|*}"
  done
}

main() {
  BEFORE="$(fingerprint)"
  printf '%sdotfiles health check%s  %s(%s, %s)%s\n' \
    "$C_BLUE" "$C_RESET" "$C_DIM" "$DOT" "$(date '+%Y-%m-%d %H:%M')" "$C_RESET"

  run_sections
  section "Read-only"
  check_readonly

  summary
  [ "$FAILS" -eq 0 ]
}

main
