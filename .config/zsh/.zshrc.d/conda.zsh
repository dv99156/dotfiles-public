__conda_setup="$('/home/volla/.local/miniconda/bin/conda' 'shell.zsh' 'hook' 2> /dev/null)"
if [ $? -eq 0 ]; then
    eval "$__conda_setup"
else
    if [ -f "/home/volla/.local/miniconda/etc/profile.d/conda.sh" ]; then
        . "/home/volla/.local/miniconda/etc/profile.d/conda.sh"
    else
        export PATH="/home/volla/.local/miniconda/bin:$PATH"
    fi
fi
unset __conda_setup
# <<< conda initialize <<<
