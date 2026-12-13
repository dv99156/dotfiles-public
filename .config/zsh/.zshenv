#!/bin/zsh
#
# .zshenv - Zsh environment file, loaded always.
#

# NOTE: .zshenv needs to live at ~/.zshenv, not in $ZDOTDIR!
if [[ -f "$HOME/.zshenv.local" ]]; then
  source "$HOME/.zshenv.local"
fi
# Set ZDOTDIR if you want to re-home Zsh.
export XDG_CONFIG_HOME=${XDG_CONFIG_HOME:-$HOME/.config}
export XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}
export XDG_CACHE_HOME=${XDG_CACHE_HOME:-$HOME/.cache}
export ZDOTDIR=${ZDOTDIR:-$XDG_CONFIG_HOME/zsh}

export CONDA_ROOT=${CONDA_ROOT:-$HOME/.local/miniconda}
export CARGO_HOME=${CARGO_HOME:-$HOME/.cargo}

# Ensure path arrays do not contain duplicates.
typeset -gU path fpath

#export CONDA_ROOT=$HOME/.local/miniconda
#export CARGO_HOME=$HOME/.cargo

path+=(
  $HOME/{,s}bin(N)
  $HOME/.local/{,s}bin(N)
  $HOME/.local/go/{,s}bin(N)
  /usr/local/{,s}bin(N)
  $HOME/.local/share/gem/ruby/3.3.0/bin(N)
  $path
)
export PATH
. "$HOME/.cargo/env"
