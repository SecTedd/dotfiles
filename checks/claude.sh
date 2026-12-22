# Health check, section "Claude Code integration": settings and scripts, the guard,
# read-only mode, the sandbox, the alerts, the prompt editor, the fleet.

# The samples of the self-tests, one per line with tabs between the fields:
# guard-samples "expected<TAB>command", readonly-samples-on and -off (the mode switched
# on or off) "expected<TAB>tool<TAB>command", announce-samples
# "expected<TAB>where you look<TAB>mode<TAB>notification type"
CLAUDE_SAMPLES="$DOT/checks/claude"

check_claude_settings() {
  if [ -L "$HOME/.claude/settings.json" ]; then
    ok "settings.json is still the repo symlink"
  else
    fail "~/.claude/settings.json was replaced by a regular file: copy changes into the repo, then stow ."
  fi
  check "settings.json is valid JSON" jq -e . "$HOME/.claude/settings.json"

  # a /plugin install writes plugins into settings.json; they are per Mac (plugins.local.json)
  if jq -e 'has("enabledPlugins") or has("extraKnownMarketplaces")' "$HOME/.claude/settings.json" >/dev/null 2>&1; then
    fail "settings.json lists plugins or marketplaces: move them to ~/.claude/plugins.local.json"
  else
    ok "no plugins or marketplaces in settings.json (they are per Mac: plugins.local.json)"
  fi
  if [ -f "$HOME/.claude/plugins.local.json" ]; then
    check "plugins.local.json is valid JSON" jq -e . "$HOME/.claude/plugins.local.json"
  fi
}

# The hook scripts named in settings.json, and all scripts in ~/.claude, must exist and parse
check_claude_scripts() {
  local bad="" s f
  for s in $(jq -r '.. | .command? // empty' "$HOME/.claude/settings.json" | grep -oE '~/\.claude/[A-Za-z0-9_.-]+\.sh' | sort -u); do
    f="$HOME/${s#\~/}"
    [ -f "$f" ] && bash -n "$f" 2>/dev/null || bad="$bad $s"
  done
  for f in "$HOME"/.claude/claude-*.sh "$HOME/.claude/statusline-command.sh"; do
    bash -n "$f" 2>/dev/null || bad="$bad $f"
  done
  if [ -z "$bad" ]; then
    ok "hook + statusline scripts exist and parse"
  else
    fail "script problems:$bad"
  fi

  local line
  line="$(printf '%s' '{"workspace":{"current_dir":"/tmp/x"},"model":{"display_name":"Test"},"effort":{"level":"high"}}' \
    | bash "$HOME/.claude/statusline-command.sh" 2>&1)"
  if printf '%s' "$line" | grep -q 'Test.*high'; then
    ok "statusline script renders model and effort"
  else
    fail "statusline script output unexpected:"
    detail "$line"
  fi
}

check_claude_hammerspoon_urls() {
  local claude_lua="$HS_CONFIG/modules/claude.lua"
  if grep -q 'claude-alert' "$claude_lua" && grep -q 'claude-mute-toggle' "$claude_lua"; then
    ok "Hammerspoon handles claude-alert / claude-mute-toggle URLs"
  else
    fail "Hammerspoon claude URL handlers missing"
  fi

  if grep -q 'caffeine-toggle' "$HS_CONFIG/modules/caffeine.lua" && grep -q 'hammerspoon://caffeine-toggle' "$TMUX_CONF"; then
    ok "Caffeine toggle reachable from tmux (prefix C -> hammerspoon://caffeine-toggle)"
  else
    fail "caffeine-toggle URL missing in caffeine.lua or tmux.conf"
  fi

  if grep -q 'urlevent.bind("flash"' "$HS_CONFIG/core/ui.lua" && ! grep -q 'display-message "' "$TMUX_CONF"; then
    ok "tmux feedback goes to Hammerspoon boxes (hammerspoon://flash), none left in the status bar"
  else
    fail "tmux still uses display-message, or the flash URL handler is missing"
  fi
}

check_guard_hooked() {
  if jq -e '.hooks.PreToolUse[]? | select(.matcher | test("Bash")) | .hooks[] | select(.command | test("claude-guard.sh"))' \
      "$HOME/.claude/settings.json" >/dev/null 2>&1; then
    ok "command guard hooked into PreToolUse for shell commands (claude-guard.sh)"
  else
    fail "settings.json has no PreToolUse hook running claude-guard.sh for Bash"
  fi
}

# grep -E rejects a pattern file with a broken regex (exit 2)
check_guard_patterns() {
  local bad="" f
  for f in guard-ask guard-deny; do
    sed -e 's/[[:space:]]*#.*//' -e '/^[[:space:]]*$/d' "$HOME/.claude/$f" | /usr/bin/grep -E -f /dev/stdin /dev/null 2>/dev/null
    [ $? -eq 2 ] && bad="$bad $f"
  done
  if [ -z "$bad" ]; then
    ok "guard-ask and guard-deny are valid extended regexes"
  else
    fail "invalid regex in:$bad"
  fi
}

# The guard's answer for one command string (the string is only matched, never run)
guard_decision() {
  local out
  out="$(jq -n --arg c "$1" '{tool_name: "Bash", tool_input: {command: $c}}' | bash "$HOME/.claude/claude-guard.sh")"
  if [ -z "$out" ]; then echo allow; else printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision'; fi
}

check_guard_decisions() {
  local bad="" expected cmd got count=0
  while IFS=$'\t' read -r expected cmd; do
    count=$((count + 1))
    got="$(guard_decision "$cmd")"
    [ "$got" = "$expected" ] || bad="$bad [$cmd -> $got, expected $expected]"
  done <"$CLAUDE_SAMPLES/guard-samples"
  if [ -z "$bad" ]; then
    ok "command guard self-test: $count sample commands decided as expected (text only, nothing ran)"
  else
    fail "command guard self-test:$bad"
  fi
}

check_claude_guard() {
  check_guard_hooked
  check_guard_patterns
  check_guard_decisions
}

check_readonly_hooked() {
  if jq -e '.hooks.PreToolUse[]? | select(.matcher | test("Edit") and test("Bash")) | .hooks[] | select(.command | test("claude-readonly.sh"))' \
      "$HOME/.claude/settings.json" >/dev/null 2>&1; then
    ok "read-only mode hooked into PreToolUse for edits and shell commands (claude-readonly.sh)"
  else
    fail "settings.json has no PreToolUse hook running claude-readonly.sh for Edit and Bash"
  fi
}

check_readonly_patterns() {
  local bad="" f
  for f in readonly-allow readonly-deny; do
    sed -e 's/[[:space:]]*#.*//' -e '/^[[:space:]]*$/d' "$HOME/.claude/$f" | /usr/bin/grep -E -f /dev/stdin /dev/null 2>/dev/null
    [ $? -eq 2 ] && bad="$bad $f"
  done
  if [ -z "$bad" ]; then
    ok "readonly-allow and readonly-deny are valid extended regexes"
  else
    fail "invalid regex in:$bad"
  fi
}

probe_pane() { tp display-message -p '#{pane_id}'; }

# probe_readonly on|off: the read-only flag of the throwaway server's pane
probe_readonly() {
  if [ "$1" = on ]; then
    tp set -p -t "$(probe_pane)" @claude_readonly 1
  else
    tp set -pu -t "$(probe_pane)" @claude_readonly
  fi
}

# The read-only hook's answer for one tool call from the throwaway pane (text only, nothing runs)
readonly_decision() {
  local tool=$1 cmd=$2 out
  out="$(jq -n --arg t "$tool" --arg c "$cmd" '{tool_name: $t, tool_input: {command: $c, file_path: "/tmp/x"}}' \
    | TMUX="$PROBE_SOCKET,0,0" TMUX_PANE="$(probe_pane)" bash "$HOME/.claude/claude-readonly.sh")"
  if [ -z "$out" ]; then echo allow; else printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision'; fi
}

# The sample calls on stdin that the hook decided otherwise than expected
readonly_mismatches() {
  local expected tool cmd got
  while IFS=$'\t' read -r expected tool cmd; do
    got="$(readonly_decision "$tool" "$cmd")"
    [ "$got" = "$expected" ] || printf ' [%s %s -> %s, expected %s]' "$tool" "$cmd" "$got" "$expected"
  done
}

check_readonly_decisions() {
  if [ -z "$(probe_pane)" ]; then
    fail "read-only self-test needs the throwaway tmux server"
    return
  fi
  local bad count on="$CLAUDE_SAMPLES/readonly-samples-on" off="$CLAUDE_SAMPLES/readonly-samples-off"
  count=$(( $(wc -l <"$on") + $(wc -l <"$off") ))
  probe_readonly on
  bad="$(readonly_mismatches <"$on")"
  probe_readonly off
  bad="$bad$(readonly_mismatches <"$off")"
  if [ -z "$bad" ]; then
    ok "read-only self-test: $count sample calls decided as expected on the throwaway pane (text only, nothing ran)"
  else
    fail "read-only self-test:$bad"
  fi
}

check_readonly_statusline() {
  local line
  probe_readonly on
  line="$(printf '%s' '{"model":{"display_name":"Test"}}' \
    | TMUX="$PROBE_SOCKET,0,0" TMUX_PANE="$(probe_pane)" bash "$HOME/.claude/statusline-command.sh" 2>&1)"
  probe_readonly off
  if printf '%s' "$line" | grep -q 'read-only'; then
    ok "status line shows the lock while the pane is read-only"
  else
    fail "status line shows no lock for a read-only pane:"
    detail "$line"
  fi
}

check_claude_readonly() {
  check_readonly_hooked
  check_readonly_patterns
  check_readonly_decisions
  check_readonly_statusline
}

# What claude-announce.sh does for one notification: "box", "sound", "box sound" or "nothing".
# where: pane (you look at Claude's pane) | elsewhere | no-tmux. Its sound player, box,
# front app and tmux are stand-ins, exported functions that the script's bash takes over,
# so nothing is heard or shown; the stand-in home folder has no mute flag
announce_outcome() {
  local where=$1 mode=$2 kind=$3 script="$HOME/.claude/claude-announce.sh" did
  did="$(
    afplay() { echo sound; }
    open() { echo box; }
    lsappinfo() { echo '"com.mitchellh.ghostty"'; }
    tmux() { [[ $* != *pane_active* ]] || echo "$LOOKING_AT_PANE"; }
    export -f afplay open lsappinfo tmux
    export HOME="$TMP/announce-home" LOOKING_AT_PANE=0 TMUX=stand-in TMUX_PANE=%0
    [ "$where" = pane ] && LOOKING_AT_PANE=1
    [ "$where" = no-tmux ] && unset TMUX TMUX_PANE
    jq -n --arg kind "$kind" '{session_id: "none", notification_type: $kind}' | bash "$script" "$mode"
  )"
  echo "${did:-nothing}" | paste -sd' ' -
}

check_claude_announce() {
  local bad="" expected where mode kind got count=0
  while IFS=$'\t' read -r expected where mode kind; do
    count=$((count + 1))
    got="$(announce_outcome "$where" "$mode" "$kind")"
    [ "$got" = "$expected" ] || bad="$bad [$where $mode $kind -> $got, expected $expected]"
  done <"$CLAUDE_SAMPLES/announce-samples"
  if [ -z "$bad" ]; then
    ok "alerts self-test: $count notifications sound always and show their box unless you look at the pane; a reminder does neither while you do"
  else
    fail "alerts self-test (claude-announce.sh):$bad"
  fi
}

claude_setting() { jq -e "$1" "$HOME/.claude/settings.json" >/dev/null 2>&1; }

check_claude_sandbox() {
  local bad=""
  claude_setting '.sandbox.enabled == true' || bad="$bad enabled"
  claude_setting '.sandbox.autoAllowBashIfSandboxed == true' || bad="$bad sandboxed-commands-prompt"
  claude_setting '.sandbox.filesystem.allowWrite | index("~/.npm") != null' || bad="$bad caches-writable"
  claude_setting '.sandbox.filesystem.allowWrite | map(select(startswith("~/go"))) | length == 0' || bad="$bad go-folder-writable"
  claude_setting '.sandbox.network.allowedDomains | index("index.crates.io") != null and index("static.crates.io") != null' || bad="$bad allowed-domains"
  claude_setting '.sandbox.network.allowedDomains | index("proxy.golang.org") != null and index("sum.golang.org") != null' || bad="$bad go-module-hosts"
  claude_setting '.sandbox.network.strictAllowlist == true' || bad="$bad strict-allowlist"
  claude_setting '.sandbox.credentials.files | map(.path) | index("~/.ssh") != null' || bad="$bad ssh-keys-hidden"
  claude_setting '.sandbox.excludedCommands | index("git push *") != null' || bad="$bad git-over-ssh-excluded"
  claude_setting '.sandbox.excludedCommands | index("docker *") != null and index("just *") != null' || bad="$bad docker-just-excluded"
  claude_setting '.permissions.allow | index("Bash(git fetch:*)") != null' || bad="$bad fetch-prompts"
  claude_setting '.permissions.ask | index("Bash(dangerouslyDisableSandbox:true)") != null' || bad="$bad retry-prompts"
  if [ -z "$bad" ]; then
    ok "Bash sandbox on: sandboxed commands and git fetch/pull run without prompts, allowlist locked (npm, PyPI, GitHub, Bitbucket, crates.io, Go modules), caches writable (nothing under ~/go), keys hidden, push and unsandboxed retries prompt, docker and just run outside through the guard"
  else
    fail "Bash sandbox settings incomplete:$bad"
  fi
}

# A session registry entry (the format Claude Code writes) for a pane of the
# throwaway server, alive as long as this script
fake_claude_session() {
  local pane=$1 location
  location="$(tp display-message -p -t "$pane" '#{session_id}:#{window_id}.#{pane_id}')"
  mkdir -p "$TMP/sessions"
  jq -n --arg pid "$$" --arg location "$location" \
    '{pid: ($pid | tonumber), name: "fake", status: "idle", tmux: $location}' >"$TMP/sessions/fake.json"
}

# A cat pane that stands in for a Claude session on the throwaway server
stand_in_pane() { tp split-window -d -P -F '#{pane_id}' cat; }

peer_of_pane() { tp show -pv -t "$1" @claude_peer; }

# Waits up to 5 s for the pane's @claude_peer to become the value
peer_becomes() {
  local pane=$1 expected=$2 i
  for i in $(seq 1 50); do
    [ "$(peer_of_pane "$pane")" = "$expected" ] && return 0
    sleep 0.1
  done
  return 1
}

# nvim's prompt editor on the throwaway server: two stand-in panes, one of them
# in the fake registry. The menu script must name that pane to the shell (ask)
# and to nvim (a single session needs no menu). nvim must open with one buffer
# (its empty startup buffer reused), pair the panes while a prompt buffer is
# current, give a second session a second buffer and keep the first one, move
# the pairing with the current buffer, paste on :w and unpair on exit.
check_claude_prompt_editor() {
  local shell_pane claude_pane other_pane chosen report peers_after
  shell_pane="$(probe_pane)"
  claude_pane="$(stand_in_pane)"
  other_pane="$(stand_in_pane)"
  fake_claude_session "$claude_pane"
  chosen="$(CLAUDE_SESSIONS_DIR="$TMP/sessions" TMUX="$PROBE_SOCKET,0,0" bash "$HOME/.claude/claude-menu.sh" --choose "$shell_pane")"
  report="$(CLAUDE_SESSIONS_DIR="$TMP/sessions" TMUX="$PROBE_SOCKET,0,0" TMUX_PANE="$shell_pane" OTHER_PANE="$other_pane" \
    XDG_STATE_HOME="$TMP/state" NVIM_LOG_FILE="$TMP/nvim.log" with_timeout 20 \
    nvim --headless --clean --listen "$TMP/nvim.sock" --cmd "set rtp+=$CONFIG/nvim" -c 'lua local prompt = require("config.claude_prompt")
      local function say(key, value) io.stdout:write(key .. "=" .. tostring(value) .. "\n") end
      local function listed() return #vim.fn.getbufinfo({ buflisted = 1 }) end
      local function peer_of(pane)
        return vim.trim(vim.system({ "tmux", "show", "-pv", "-t", pane, "@claude_peer" }, { text = true }):wait().stdout or "")
      end
      local mine, other = vim.env.TMUX_PANE, vim.env.OTHER_PANE
      prompt.setup()
      prompt.open()
      say("PICKED", vim.wait(5000, function() return vim.b.claude_pane ~= nil end))
      local first, claude = vim.api.nvim_get_current_buf(), vim.b.claude_pane or ""
      say("BUFFERS", listed())
      say("FILETYPE", vim.bo.filetype)
      say("PEER", peer_of(claude))
      vim.api.nvim_buf_set_lines(first, 0, -1, false, { "hello from nvim" })
      prompt.open(other)
      say("SECOND", vim.api.nvim_get_current_buf() ~= first and listed() == 2)
      say("MOVED", peer_of(other) == mine and peer_of(claude) == "")
      prompt.open(claude)
      say("BACK", vim.api.nvim_get_current_buf() == first and listed() == 2)
      say("RETURNED", peer_of(claude) == mine and peer_of(other) == "")
      vim.cmd.write()
      say("MODIFIED", vim.bo.modified)' -c 'qa!' 2>&1)"
  sleep 1
  peers_after="$(peer_of_pane "$claude_pane")$(peer_of_pane "$other_pane")$(peer_of_pane "$shell_pane")"
  if [ "$chosen" = "$claude_pane" ] && has_line "$report" 'PICKED=true' && has_line "$report" 'BUFFERS=1' \
      && has_line "$report" 'FILETYPE=' && has_line "$report" "PEER=$shell_pane" && has_line "$report" 'SECOND=true' \
      && has_line "$report" 'MOVED=true' && has_line "$report" 'BACK=true' && has_line "$report" 'RETURNED=true' \
      && has_line "$report" 'MODIFIED=false' && [ -z "$peers_after" ] \
      && tp capture-pane -p -t "$claude_pane" | grep -q 'hello from nvim'; then
    ok "prompt editor: one buffer per session (no startup leftover), the pairing follows the current buffer, :w pastes, exit unpairs"
  else
    fail "prompt editor (claude-menu.sh --choose/--pick, nvim lua/config/claude_prompt.lua) self-test:"
    detail "chosen=$chosen peers after exit=$peers_after"
    detail "$report"
  fi
  tp kill-pane -t "$claude_pane"
  tp kill-pane -t "$other_pane"
}

# The editor's pane dies (closed, terminal gone): tmux hangs up on nvim, whose
# exit hook must still unpair the Claude pane
check_claude_prompt_hangup() {
  local claude_pane editor_pane
  claude_pane="$(stand_in_pane)"
  editor_pane="$(tp split-window -d -P -F '#{pane_id}' \
    "XDG_STATE_HOME=$TMP/state NVIM_LOG_FILE=$TMP/nvim.log nvim --clean --cmd 'set rtp+=$CONFIG/nvim' -c 'lua require(\"config.claude_prompt\").setup()' -c 'ClaudePrompt $claude_pane'")"
  if ! peer_becomes "$claude_pane" "$editor_pane"; then
    fail "prompt editor: nvim in a pane did not pair with its Claude pane (peer: $(peer_of_pane "$claude_pane"))"
    tp kill-pane -t "$editor_pane"
  elif tp kill-pane -t "$editor_pane" && peer_becomes "$claude_pane" ""; then
    ok "prompt editor: a killed editor pane still unpairs its Claude pane"
  else
    fail "prompt editor: @claude_peer stays on the Claude pane after its editor pane was killed"
  fi
  tp kill-pane -t "$claude_pane"
}

# Three fake sessions, alive as long as this script, last active in the order bravo,
# charlie, alpha; bravo runs in the given pane of the throwaway server, the other
# two outside tmux; a fourth, newest, has no pid (a probe of pid 0 would count as alive)
fake_fleet() {
  local pane=$1 name status at location
  mkdir -p "$TMP/fleet"
  while read -r name status at; do
    jq -n --arg pid "$$" --arg name "$name" --arg status "$status" --argjson at "$at" \
      '{pid: ($pid | tonumber), name: $name, status: $status, statusUpdatedAt: $at}' >"$TMP/fleet/$name.json"
  done <<'EOF'
alpha busy 1
charlie idle 2
EOF
  location="$(tp display-message -p -t "$pane" '#{session_id}:#{window_id}.#{pane_id}')"
  jq -n --arg pid "$$" --arg location "$location" \
    '{pid: ($pid | tonumber), name: "bravo", status: "waiting", statusUpdatedAt: 3, tmux: $location}' >"$TMP/fleet/bravo.json"
  jq -n '{name: "delta", status: "busy", statusUpdatedAt: 4}' >"$TMP/fleet/delta.json"
}

# The fleet segment for the fake sessions on the throwaway server, as tmux gets it
# and with the colors and mouse ranges stripped
fleet_raw() {
  CLAUDE_SESSIONS_DIR="$TMP/fleet" TMUX="$PROBE_SOCKET,0,0" bash "$HOME/.claude/claude-fleet.sh" "$@"
}
fleet_segment() { fleet_raw "$@" | sed 's/#\[[^]]*\]//g'; }

# Waits up to 5 s for a client of the throwaway server to sit on that session and pane
client_reaches() {
  local session=$1 pane=$2 i
  for i in $(seq 1 50); do
    tp list-clients -F '#{client_session} #{pane_id}' | grep -qx "$session $pane" && return 0
    sleep 0.1
  done
  return 1
}

# A click on a fleet dot: a nested client of the throwaway server shows the fake
# fleet at the left of its status bar; a mouse click on bravo's name, written into
# the client's pane the way a terminal sends it, must take the client to bravo's
# session and pane
check_claude_fleet_click() {
  local target=$1 client_pane rows i
  tp new-session -d -s fleet-clicker 'sleep 120'
  tp set -t fleet-clicker status-left "$(fleet_raw)"
  tp set -t fleet-clicker status-right ""
  client_pane="$(tp split-window -d -t probe -P -F '#{pane_id}' "env -u TMUX tmux -L $PROBE attach -t fleet-clicker")"
  for i in $(seq 1 50); do
    tp list-clients -F '#{client_session}' | grep -qx fleet-clicker && break
    sleep 0.1
  done
  sleep 0.5 # the status bar must have been drawn once: that is when its ranges exist
  rows="$(tp display-message -p -t "$client_pane" '#{pane_height}')"
  tp send-keys -t "$client_pane" -l "$(printf '\033[<0;4;%sM\033[<0;4;%sm' "$rows" "$rows")"
  if client_reaches fleet-target "$target"; then
    ok "fleet click: a click on a dot takes the tmux client to that Claude's pane"
  else
    fail "fleet click: the nested client stayed on $(tp list-clients -F '#{client_session} #{pane_id}' | tr '\n' ' ')"
  fi
  tp kill-session -t fleet-clicker # detaches the nested client, whose pane closes with it
}

check_claude_fleet() {
  local target all narrow raw
  target="$(tp new-session -d -P -F '#{pane_id}' -s fleet-target 'sleep 120')"
  fake_fleet "$target"
  all="$(fleet_segment)"
  narrow="$(fleet_segment 1)"
  raw="$(fleet_raw)"
  if [ "$all" = "● bravo  ○ charlie  ● alpha  " ] && [ -z "$narrow" ] \
      && [[ $raw == "#[range=user|${target#%}]#[fg=#f38ba8,bold]●#[default] bravo  #[norange]#[fg="* ]]; then
    ok "fleet dots: live sessions newest first, none without a pid, the one in tmux marked with its pane, left out when the client is too narrow"
  else
    fail "fleet dots (claude-fleet.sh) self-test: all=[$all] narrow=[$narrow] raw=[$raw]"
  fi
  check_claude_fleet_click "$target"
  tp kill-session -t fleet-target
}

check_claude() {
  check_claude_settings
  check_claude_scripts
  check_claude_guard
  check_claude_readonly
  check_claude_sandbox
  check_claude_announce
  check_claude_fleet
  check_claude_prompt_editor
  check_claude_prompt_hangup
  check_claude_hammerspoon_urls
  [ -e "$HOME/.claude/announce-muted" ] && info "Claude sounds are muted"
}
