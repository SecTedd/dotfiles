# Environment for this Mac only (git-ignored). Sourced at the end of
# ~/.config/shell/env.sh by fish and zsh, so POSIX sh only.
# path_prepend / path_append are available; they add a folder even before it exists.

#path_append "$HOME/work/scripts/bin"

# Go modules in private repos on another host: fetched straight from it, and their paths are
# not sent to Go's public proxy and checksum database (env.sh sets this for GitHub)
#export GOPRIVATE="$GOPRIVATE,bitbucket.org/your-workspace/*"
