_osc7_cwd() {
  local LC_ALL=C
  local i char encoded=""
  for (( i = 1; i <= ${#PWD}; i++ )); do
    char=${PWD[i]}
    if [[ $char == [A-Za-z0-9._~/-] ]]; then
      encoded+=$char
    else
      printf -v char '%%%02X' "'$char"
      encoded+=$char
    fi
  done
  printf '\e]7;file://%s%s\e\\' "${HOST:-$(hostname)}" "$encoded"
}
