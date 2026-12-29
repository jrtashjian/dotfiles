# Omarchy environment (OMARCHY_PATH + PATH), needed even for non-interactive shells
[[ -r /usr/share/omarchy/default/bash/env-bootstrap ]] && source /usr/share/omarchy/default/bash/env-bootstrap

# If not running interactively, don't do anything else (leave this above the rc source)
[[ $- != *i* ]] && return

# All the default Omarchy aliases and functions
# (don't mess with these directly, just overwrite them here!)
source "$OMARCHY_PATH/default/bash/rc"

# Personal aliases. command ls is the real ls, not an alias.
# These are the full set, so this file works on machines without Omarchy.

alias ls='command ls --color=auto -F'
alias la='command ls --color=auto -A'
alias ld='command ls --color=auto -d */'
alias ll='command ls --color=auto -alh'
alias lr='command ls --color=auto -R'
alias lc='find . -type f | wc -l'
alias lb='command ls --color=auto -lhSA'
alias lm='command ls --color=auto -lhAt'

alias grep='grep --color=auto'

alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias .....='cd ../../../..'

alias myip='curl icanhazip.com'

alias gs='git status'
alias ga='git add'
alias gaa='git add --all'
alias gc='git commit'
alias gcm='git commit -m'
alias gp='git push'
alias gpl='git pull'
alias gf='git fetch'
alias gl='git log --oneline --graph --decorate'
alias gd='git diff'
alias gco='git checkout'
alias gbr='git branch'
alias gundo='git reset --soft HEAD~1'

# OpenCode
alias opencode-session-clear='opencode session list --format json | jq -r ".[].id" | xargs -r -n1 opencode session delete'
