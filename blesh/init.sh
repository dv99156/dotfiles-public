ble-face -s auto_complete fg=242,bg=none
bleopt prompt_ps1_transient=always

set -o vi
eval "$(atuin init bash)"
eval "$(zoxide init bash)"
eval "$(starship init bash)"
