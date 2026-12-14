
unalias tail 2>/dev/null

function tail {
  if [[ -t 1 ]]; then
    command tail "$@" | bat --paging=never --plain
  else
    command tail "$@"
  fi
}
