# Health check, section "git": where the config lives, the identities, the tools.

check_git_config_location() {
  local origin
  origin="$(git config --global --show-origin --get core.pager 2>/dev/null | awk '{print $1}')"
  if [ "$origin" = "file:$CONFIG/git/config" ]; then
    ok "global config read from ~/.config/git/config"
  else
    fail "global git config is not ~/.config/git/config"
  fi
}

check_git_identity() {
  local name mail
  name="$(git config --global --includes user.name)"
  mail="$(git config --global --includes user.email)"
  if [ -z "$name" ] || [ -z "$mail" ]; then
    fail "user.name/user.email missing in ~/.config/git/config.local"
  elif [ "$name" = "Your Name" ] || [ "$mail" = "you@example.com" ]; then
    fail "git identity is still the template placeholder: edit ~/.config/git/config.local"
  else
    ok "git identity: $name <$mail> (config.local)"
  fi
}

# The includeIf "gitdir:<folder>" entries of config.local as "<folder>\t<included file>" lines
git_folder_identities() {
  awk '
    /^\[includeIf "gitdir:/ { match($0, /gitdir:[^"]*/); f = substr($0, RSTART + 7, RLENGTH - 7) }
    f && /^[[:space:]]*path[[:space:]]*=/ { sub(/^[^=]*=[[:space:]]*/, ""); print f "\t" $0; f = "" }
  ' "$CONFIG/git/config.local"
}

# Every folder identity must point to an existing file, and a repo in that folder must get its email
check_git_folder_identities() {
  local folder inc mail repo
  while IFS=$'\t' read -r folder inc; do
    [ -n "$folder" ] || continue
    folder="${folder/#\~/$HOME}"
    inc="${inc/#\~/$HOME}"
    if [ ! -f "$inc" ]; then
      fail "includeIf for $folder points to a missing file: $inc"
      continue
    fi
    mail="$(git config -f "$inc" user.email)"
    repo="$(find "$folder" -maxdepth 3 -name .git -print -quit 2>/dev/null | xargs -I{} dirname {} 2>/dev/null)"
    if [ -z "$repo" ]; then
      info "includeIf $folder -> $mail (no repo there yet to verify)"
    elif [ "$(git -C "$repo" config user.email)" = "$mail" ]; then
      ok "repos under $folder commit as $mail"
    else
      fail "a repo under $folder does not get the includeIf email $mail"
    fi
  done < <(git_folder_identities)
}

check_git_tools() {
  case "$(git config --get core.pager)" in
    delta*) ok "delta is the pager" ;;
    *) fail "core.pager is not delta" ;;
  esac

  if git config --get merge.mergiraf.driver | grep -q mergiraf; then
    ok "mergiraf merge driver configured"
  else
    fail "mergiraf merge driver not configured"
  fi

  if (cd "$TMP/proj" && git check-attr merge -- a.ts | grep -q 'merge: mergiraf'); then
    ok "global attributes use mergiraf (e.g. *.ts)"
  else
    fail "global git attributes not applied"
  fi

  if (cd "$TMP/proj" && git check-ignore -q .claude/settings.local.json); then
    ok "global git ignore applied (.claude/settings.local.json)"
  else
    fail "global git ignore not applied"
  fi
}

check_git() {
  check_git_config_location
  if [ -f "$CONFIG/git/config.local" ]; then
    check_git_identity
    check_git_folder_identities
  else
    warn "no ~/.config/git/config.local: git has no name/email on this Mac (see README)"
  fi
  check_git_tools
}
