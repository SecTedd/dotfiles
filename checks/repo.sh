# Health check, section "Repo": no secrets or personal data, the ignores, the templates,
# the scripts' syntax.

# Files that must be git-ignored: runtime state, secrets, the per-machine local files
# (and every compiled helper, see compiled_helpers)
IGNORED_FILES=".config/fish/fish_variables .config/lazygit/state.yml .config/lazygit/state.yml.lock
  .config/yazi/flavors/x .npmrc
  .ssh/id_ed25519 .DS_Store .config/git/config.local .config/shell/env.local.sh .ssh/config.local
  .config/hammerspoon/config.local.lua .claude/plugins.local.json .claude/.cc-writes/x"

TEMPLATES="git/config.local ssh/config.local shell/env.local.sh hammerspoon/config.local.lua
  claude/plugins.local.json"

SECRET_PATTERNS='_authToken|BEGIN [A-Z ]*PRIVATE KEY|ghp_[A-Za-z0-9]{20}|github_pat_|xox[abpr]-'
SECRET_PATTERNS="$SECRET_PATTERNS"'|AKIA[0-9A-Z]{16}|sk-ant-|ATBB[A-Za-z0-9]{20}'
SECRET_PATTERNS="$SECRET_PATTERNS"'|(password|passwd|secret|api[_-]?key)[[:space:]]*[:=][[:space:]]*["'"'"']?[A-Za-z0-9/+]{8,}'

# Email addresses and home paths have no place in the repo (they belong in the local files)
PERSONAL_PATTERNS='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}|/Users/[A-Za-z0-9._-]+'
PERSONAL_ALLOWED=':(git|noreply)@|@users\.noreply|@example\.com'

check_secrets() {
  local files=$1 secrets
  secrets="$(grep_repo -nIE "$SECRET_PATTERNS")"
  if [ -z "$secrets" ]; then
    ok "no secrets found in $(count_lines "$files") repo files"
  else
    fail "possible secrets:"
    detail "$secrets"
  fi
}

check_forbidden_files() {
  local files=$1 bad
  bad="$(printf '%s\n' "$files" | grep -E '(^|/)\.npmrc$|^\.ssh/.+' | grep -v '^\.ssh/config$')"
  if [ -z "$bad" ]; then
    ok "no .npmrc or SSH keys in the repo"
  else
    fail "files that must not be in the repo:"
    detail "$bad"
  fi
}

# The programs setup.sh compiles from the helpers' Swift sources, as paths in the repo
compiled_helpers() { helpers | sed 's|^|.config/hammerspoon/modules/|'; }

check_gitignore() {
  local not_ignored="" f
  for f in $IGNORED_FILES $(compiled_helpers); do
    (cd "$DOT" && git check-ignore -q "$f") || not_ignored="$not_ignored $f"
  done
  if [ -z "$not_ignored" ]; then
    ok "runtime files, secrets and local files are git-ignored"
  else
    fail "not git-ignored:$not_ignored"
  fi
}

check_templates() {
  local bad="" f
  for f in $TEMPLATES; do
    if [ ! -f "$DOT/templates/$f" ] || (cd "$DOT" && git check-ignore -q "templates/$f"); then
      bad="$bad $f"
    fi
  done
  if [ -z "$bad" ]; then
    ok "templates for the local files exist and are tracked"
  else
    fail "template missing or git-ignored:$bad"
  fi
}

check_script_syntax() {
  local bad="" f
  for f in "$DOT"/setup.sh "$DOT"/health-check.sh "$DOT"/macos.sh "$DOT"/lib/common.sh "$DOT"/checks/*.sh; do
    bash -n "$f" 2>/dev/null || bad="$bad ${f#"$DOT/"}"
  done
  for f in setup.sh macos.sh; do
    [ -x "$DOT/$f" ] || bad="$bad $f(not executable)"
  done
  if [ -z "$bad" ]; then
    ok "setup.sh, health-check.sh with checks/, macos.sh and lib/common.sh parse; setup.sh and macos.sh are executable"
  else
    fail "script problems:$bad"
  fi
}

check_machine_agnostic() {
  local personal
  personal="$(grep_repo -nIoE "$PERSONAL_PATTERNS" | grep -vE "$PERSONAL_ALLOWED")"
  if [ -z "$personal" ]; then
    ok "repo is machine-agnostic (no emails or /Users/ paths)"
  else
    fail "personal data in the repo (move to a local file):"
    detail "$personal"
  fi
}

check_repo() {
  local files
  files="$(repo_files)"
  if [ -z "$files" ]; then
    warn "not a git repo or no files (skipping secret scan)"
    return
  fi
  check_secrets "$files"
  check_forbidden_files "$files"
  check_gitignore
  check_templates
  check_script_syntax
  check_machine_agnostic

  local changes
  changes="$(cd "$DOT" && git status --porcelain | wc -l | tr -d ' ')"
  [ "$changes" -gt 0 ] && info "$changes uncommitted changes in the repo"
}
