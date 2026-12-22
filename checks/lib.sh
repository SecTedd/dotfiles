# checks/lib.sh: what the sections of the health check (checks/*.sh) share. Sourced by
# health-check.sh, which sets DOT (the repo) and TMP (its temp dir) first.

FISH=/opt/homebrew/bin/fish
CONFIG="$HOME/.config"

# Every file in the repo with its size and mtime, hashed: proves nothing changed
fingerprint() {
  find "$DOT" -path "$DOT/.git" -prune -o -type f -print0 \
    | xargs -0 stat -f '%N %z %m' \
    | LC_ALL=C sort \
    | shasum
}

# The repo's tracked and untracked (not ignored) files
repo_files() {
  (cd "$DOT" && git ls-files --cached --others --exclude-standard 2>/dev/null)
}

# grep across the repo files, except the health check itself (it contains the patterns it searches for)
grep_repo() {
  (cd "$DOT" && repo_files | grep -v -E '^health-check\.sh$|^checks/' | tr '\n' '\0' | xargs -0 grep "$@" 2>/dev/null)
}

count_words() { echo "$1" | wc -w | tr -d ' '; }
count_lines() { printf '%s\n' "$1" | wc -l | tr -d ' '; }

# Does the text contain this exact line?
has_line() { printf '%s\n' "$1" | grep -qx -- "$2"; }
# The value after "KEY=" in the text
value_of() { printf '%s\n' "$1" | sed -n "s/^$2=//p"; }

# A shell started with an empty environment, the way launchd starts a terminal
fresh_zsh() { env -i HOME="$HOME" USER="$USER" TERM=dumb /bin/zsh "$@"; }
fresh_fish() { env -i HOME="$HOME" USER="$USER" TERM=xterm-256color "$FISH" "$@"; }

now_seconds() { perl -MTime::HiRes=time -e 'printf "%.3f", time'; }
