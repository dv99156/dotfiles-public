_nvim_term_sync() {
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

  # Expand the actual rendered Starship $PROMPT from this live Zsh session
  local rendered_prompt="${(%)PROMPT}"
  # Base64-encode so newlines and ESC bytes pass safely inside a single OSC frame
  local b64_prompt=$(print -rn -- "$rendered_prompt" | base64 | tr -d '\n')
  printf '\e]777;prompt;%s\e\\' "$b64_prompt"
}

