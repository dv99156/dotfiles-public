nv() {
  if [[ -n "$NVIM" ]]; then
    if (( $# == 0 )); then
      print -u2 "Usage: nv <file>..."
      return 1
    fi
    # Resolve relative paths against Zsh's $PWD before sending to parent Neovim
    local -a abs_files=()
    local f
    for f in "$@"; do
      abs_files+=("${f:A}")
    done
    command nvim --server "$NVIM" --remote "${abs_files[@]}"
  else
    command nvim "$@"
  fi
}
