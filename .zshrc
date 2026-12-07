# Emergency fallback only: the everyday shell is fish (~/.config/fish).
# Environment (PATH, EDITOR, nvm, ...) comes from ~/.config/shell/env.sh via ~/.zshenv.

# Normal (emacs) line editing; zsh would pick vi mode because EDITOR=nvim
bindkey -e

# Completion cache; compinit doesn't create its folder (XDG_CACHE_HOME: the health check
# points it at its temp dir)
zsh_cache="${XDG_CACHE_HOME:-$HOME/.cache}/zsh"
[[ -d $zsh_cache ]] || mkdir -p "$zsh_cache"
autoload -Uz compinit && compinit -d "$zsh_cache/zcompdump"

# No saved history: macOS's /etc/zshrc would keep it in ~/.zsh_history
unset HISTFILE

PROMPT='%F{blue}%~%f %(?.%F{green}.%F{red})❯%f '
