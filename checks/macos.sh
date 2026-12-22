# Health check, section "macOS preferences": what macos.sh sets, and lib/nested.jq.

# macos.sh --check compares every value it sets with this Mac and changes nothing: its
# failures are values still to apply, its warnings nested values that differ from macos/
check_macos_prefs() {
  local report failures warnings
  report="$(bash "$DOT/macos.sh" --check 2>&1)"
  failures="$(printf '%s\n' "$report" | sed -n 's/^  ✘ //p')"
  warnings="$(printf '%s\n' "$report" | sed -n 's/^  ! //p')"
  if [ -z "$failures" ] && [ -z "$warnings" ]; then
    ok "macOS preferences as macos.sh sets them (keyboard, trackpad, screen zoom, appearance, Dock, windows, menu bar, Finder, system shortcuts, keyboard layouts)"
    return
  fi
  if [ -n "$failures" ]; then
    fail "macOS preferences not as macos.sh sets them (./macos.sh applies them, most take effect at the next login):"
    detail "$failures"
  fi
  if [ -n "$warnings" ]; then
    warn "macOS nested preferences: this Mac and macos/ differ:"
    detail "$warnings"
  fi
}

nested_jq() { jq -n -L "$DOT/lib" "include \"nested\"; $1" 2>&1; }

# lib/nested.jq on sample values, nothing is read from or written to this Mac: a file in
# macos/ changes exactly what it names, and --save keeps a stored false
check_macos_nested_merge() {
  local bad="" name expression
  while IFS=$'\t' read -r name expression; do
    [ "$(nested_jq "$expression")" = true ] || bad="$bad $name"
  done <<'EOF'
other-entries-stay	merged({"1":{"enabled":true},"2":{"enabled":true}}; {"1":{"enabled":false}}) == {"1":{"enabled":false},"2":{"enabled":true}}
other-fields-stay	merged({"1":{"enabled":true,"value":{"parameters":[32,49,262144]}}}; {"1":{"enabled":false}}) == {"1":{"enabled":false,"value":{"parameters":[32,49,262144]}}}
key-codes-replaced	merged({"1":{"value":{"parameters":[1,2,3]}}}; {"1":{"value":{"parameters":[4]}}}) == {"1":{"value":{"parameters":[4]}}}
never-written	merged(null; {"9":{"enabled":false}}) == {"9":{"enabled":false}}
only-differing-unset	unset({"1":{"enabled":false,"value":1},"2":{"enabled":true}}; {"1":{"enabled":false},"2":{"enabled":false}}) == ["2"]
list-items-added	merged([{"a":1},{"b":2}]; [{"b":2},{"c":3}]) == [{"a":1},{"b":2},{"c":3}]
list-extra-items-stay	unset([{"a":1},{"b":2}]; [{"b":2}]) == []
save-named-fields	saved({"1":{"enabled":false,"value":{"parameters":[1]}},"2":{"enabled":true}}; {"1":{"enabled":true}}; []) == {"1":{"enabled":false}}
save-takes-on	saved({"1":{"enabled":true},"2":{"enabled":false}}; null; ["2"]) == {"2":{"enabled":false}}
save-keeps-missing	saved({}; {"5":{"enabled":false}}; []) == {"5":{"enabled":false}}
unknown-number	unknown({"1":{}}; ["1","7"]) == "7"
EOF
  if [ -z "$bad" ]; then
    ok "nested preferences: a file in macos/ sets only what it names (lib/nested.jq self-test)"
  else
    fail "lib/nested.jq self-test failed:$bad"
  fi
}

check_macos() {
  check_macos_prefs
  check_macos_nested_merge
}
