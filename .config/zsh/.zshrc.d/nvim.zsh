nvim() {
  local exit_code=42
  local start_ts elapsed

  while (( exit_code == 42 )); do
    start_ts=$EPOCHSECONDS
    command nvim "$@"
    exit_code=$?
    elapsed=$(( EPOCHSECONDS - start_ts ))

    if (( exit_code == 42 && elapsed < 2 )); then
      print -u2 "nvim exited with 42 in ${elapsed}s; aborting restart loop."
      return 42
    fi
  done

  return $exit_code
}
