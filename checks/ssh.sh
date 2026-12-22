# Health check, section "SSH": the hosts of the local file, the keychain and agent,
# and with --online a login to every host.

SSH_HOSTS="" # the Host entries of ~/.ssh/config.local (patterns like * skipped); no provider names here

read_ssh_hosts() {
  if [ -f "$HOME/.ssh/config.local" ]; then
    SSH_HOSTS="$(awk 'tolower($1)=="host"{for(i=2;i<=NF;i++) if ($i !~ /[*?!]/) print $i}' "$HOME/.ssh/config.local" | sort -u)"
    [ -n "$SSH_HOSTS" ] || info "no Host entries in ~/.ssh/config.local"
  else
    warn "no ~/.ssh/config.local: no hosts/keys set up on this Mac (see README)"
  fi
}

# The value of one keyword in `ssh -G` output (the host's effective settings,
# "keyword value..." per line); the first line for a keyword that repeats
ssh_setting() { printf '%s\n' "$1" | awk -v keyword="$2" '$1==keyword{$1=""; sub(/^ /, ""); print; exit}'; }

# ssh keeps the host's key under HostKeyAlias when one is set, in any of its
# UserKnownHostsFile entries (two defaults when unset), as gcloud's IAP hosts do
host_key_known() {
  local config=$1 host=$2 name file
  name="$(ssh_setting "$config" hostkeyalias)"
  for file in $(ssh_setting "$config" userknownhostsfile); do
    ssh-keygen -F "${name:-$host}" -f "${file/#\~/$HOME}" >/dev/null 2>&1 && return 0
  done
  return 1
}

check_ssh_hosts() {
  local h config key
  for h in $SSH_HOSTS; do
    config="$(ssh -G "$h" </dev/null 2>/dev/null)"
    key="$(ssh_setting "$config" identityfile)"
    key="${key/#\~/$HOME}"
    if [ -f "$key" ]; then
      ok "$h: key exists ($key)"
    else
      fail "$h: key missing: $key"
    fi
    if host_key_known "$config" "$h"; then
      ok "$h: host key known"
    else
      warn "$h: host key not in its known_hosts file yet (first connection asks)"
    fi
  done
}

# ssh -G doesn't print Apple's UseKeychain option, so read the config itself
check_ssh_keychain() {
  if grep -qiE '^[[:space:]]*UseKeychain[[:space:]]+yes' "$HOME/.ssh/config"; then
    ok "UseKeychain enabled"
  else
    warn "UseKeychain not enabled"
  fi
}

check_ssh_agent() {
  local launchd_sock agents
  launchd_sock="$(launchctl print "gui/$(id -u)/com.openssh.ssh-agent" 2>/dev/null | awk '$1=="SSH_AUTH_SOCK"{print $3; exit}')"
  if [ -z "$launchd_sock" ]; then
    fail "macOS's ssh-agent (launchd) is not set up"
  elif [ "${SSH_AUTH_SOCK:-}" = "$launchd_sock" ]; then
    ok "SSH_AUTH_SOCK is macOS's agent"
  elif [ -n "${SSH_AUTH_SOCK:-}" ] && [ ! -S "$SSH_AUTH_SOCK" ]; then
    warn "this shell has a stale SSH_AUTH_SOCK (started before the agent cleanup); new shells get macOS's agent"
  else
    warn "SSH_AUTH_SOCK is not macOS's agent: ${SSH_AUTH_SOCK:-unset}"
  fi

  agents="$(pgrep -x ssh-agent | wc -l | tr -d ' ')"
  if [ "$agents" -le 1 ]; then
    ok "no stray ssh-agents ($agents running)"
  else
    warn "$agents ssh-agent processes running"
  fi

  if [ -n "$launchd_sock" ] && SSH_AUTH_SOCK="$launchd_sock" ssh-add -l >/dev/null 2>&1; then
    ok "a key is loaded in macOS's agent"
  else
    warn "no key loaded in the agent yet (loads on first use via AddKeysToAgent + Keychain)"
  fi
}

# No command is sent: a plain server's shell ends on the closed input and returns 0,
# git hosts refuse a shell but say that the key authenticated ("successfully
# authenticated", "Welcome", "logged in as"); GitHub rejects any command instead
check_ssh_logins() {
  [ -z "$SSH_HOSTS" ] && warn "--online: no hosts in ~/.ssh/config.local to test"
  local h out rc
  for h in $SSH_HOSTS; do
    out="$(with_timeout 20 ssh -T -o BatchMode=yes -o ConnectTimeout=10 "$h" 2>&1 </dev/null)"
    rc=$?
    if [ $rc -eq 0 ] || printf '%s' "$out" | grep -qiE 'authenticated|welcome|logged in'; then
      ok "$h: SSH login works"
    else
      fail "$h: SSH login failed:"
      detail "$out"
    fi
  done
}

check_ssh() {
  read_ssh_hosts
  check_ssh_hosts
  check_ssh_keychain
  check_ssh_agent
  [ $ONLINE -eq 1 ] && check_ssh_logins
}
