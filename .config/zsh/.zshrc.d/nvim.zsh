nvim() {
  # 1. If already inside a Neovim :terminal, open files in the parent server
  if [[ -n "$NVIM" ]]; then
    if (( $# > 0 )); then
      command nvim --server "$NVIM" --remote "$@"
    else
      print -u2 "Already inside Neovim ($NVIM). Pass file paths to open them in the active server."
    fi
    return $?
  fi

  # 2. Support optional --session=<name> flag (defaults to "main")
  local name="main"
  local -a args=()
  local arg
  for arg in "$@"; do
    if [[ "$arg" == --session=* ]]; then
      name="${arg#--session=}"
    else
      args+=("$arg")
    fi
  done

  local nvim_bin="$(whence -p nvim)"
  local sock="/tmp/nvim-${USER}-${name}.sock"
  local log="/tmp/nvim-${USER}-${name}.log"
  local exit_code=42
  local start_ts elapsed tries

  # 3. Restart loop: exit code 42 (<leader>qr) restarts the headless server and reattaches UI
  while (( exit_code == 42 )); do
    start_ts=$EPOCHSECONDS

    # Remove stale socket if no server is responding
    if [[ -S "$sock" ]] && ! "$nvim_bin" --server "$sock" --remote-expr "1" >/dev/null 2>&1; then
      rm -f "$sock"
    fi

    # Start detached headless server inside a subshell to suppress Zsh job control messages
    if [[ ! -S "$sock" ]]; then
      : > "$log"
      (setsid "$nvim_bin" --headless --listen "$sock" >"$log" 2>&1 </dev/null &)
      tries=0
      while [[ ! -S "$sock" && $tries -lt 200 ]]; do
        sleep 0.05
        (( tries++ ))
      done

      if [[ ! -S "$sock" ]]; then
        print -u2 "Failed to start headless nvim server at $sock:"
        cat "$log" >&2
        return 1
      fi
    fi

    # Open any passed files/args in the headless server before attaching the UI
    if (( ${#args[@]} > 0 )); then
      "$nvim_bin" --server "$sock" --remote "${args[@]}"
      args=()
    fi

    "$nvim_bin" --server "$sock" --remote-ui
    exit_code=$?
    elapsed=$(( EPOCHSECONDS - start_ts ))

    if (( exit_code == 42 )); then
      sleep 0.1
      if (( elapsed < 2 )); then
        print -u2 "nvim exited with 42 in ${elapsed}s; aborting restart loop."
        return 42
      fi
    fi
  done

  return $exit_code
}
