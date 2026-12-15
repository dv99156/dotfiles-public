#!/usr/bin/env bash
set -euo pipefail

target="${1:?Usage: winclip-bridge user@host}"

remote_loop='
set -eu
state_dir="$HOME/.local/state/winclip"
mkdir -p "$state_dir"
chmod 700 "$state_dir"

req="$state_dir/req.fifo"
res="$state_dir/res.fifo"
[ -p "$req" ] || mkfifo -m 600 "$req"
[ -p "$res" ] || mkfifo -m 600 "$res"

while true; do
  if IFS= read -r _ < "$req"; then
    printf "GET\n"
    if IFS= read -r b64; then
      printf "%s" "$b64" | base64 -d > "$res"
    fi
  fi
done
'

cleanup() {
  if [[ -n "${SSH_PROC_PID:-}" ]] && kill -0 "$SSH_PROC_PID" 2>/dev/null; then
    kill "$SSH_PROC_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM

while true; do
  # Wait until the primary interactive SSH session has authenticated the ControlMaster socket
  if ! ssh -O check "$target" >/dev/null 2>&1; then
    sleep 1
    continue
  fi

  coproc SSH_PROC { ssh -T "$target" "sh -c $(printf '%q' "$remote_loop")"; }

  while IFS= read -r line <&"${SSH_PROC[0]}"; do
    if [[ "$line" == "GET" ]]; then
      b64=$(tr -d '\r' </dev/clipboard 2>/dev/null | base64 -w 0)
      printf '%s\n' "$b64" >&"${SSH_PROC[1]}"
    fi
  done

  wait "$SSH_PROC_PID" 2>/dev/null || true
  sleep 1
done
