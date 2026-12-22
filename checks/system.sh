# Health check, section "System": Homebrew and the login shell.

check_system() {
  check "Homebrew installed" has brew

  local login_shell
  login_shell="$(dscl . -read "/Users/$USER" UserShell 2>/dev/null | awk '{print $2}')"
  if [ "$login_shell" = "$FISH" ]; then
    ok "login shell is fish"
  else
    fail "login shell is ${login_shell:-unknown}, expected $FISH"
  fi

  check "fish listed in /etc/shells" grep -qx "$FISH" /etc/shells
}
