unalias ls ll la l lt lsa lsd 2>/dev/null

if command -v eza >/dev/null 2>&1; then
  function ls {
    local -a eza_opts
    local -a args
    local opt
    local has_d=0

    eza_opts=(--icons=auto --group-directories-first)

    for arg in "$@"; do
      case "$arg" in
        --*)
          args+=("$arg")
          ;;
        -*)
          for (( i=1; i<${#arg}; i++ )); do
            opt="${arg:$i:1}"
            case "$opt" in
              t) eza_opts+=(--sort=modified) ;;
              S) eza_opts+=(--sort=size) ;;
              s) eza_opts+=(--long --blocksize) ;;
              X) eza_opts+=(--sort=extension) ;;
              c) eza_opts+=(--changed) ;;
              u) eza_opts+=(--accessed) ;;
              A) eza_opts+=(--almost-all) ;;
              R) eza_opts+=(--recurse) ;;
              d) eza_opts+=(--treat-dirs-as-files); has_d=1 ;;
              h) ;;
              p|F) eza_opts+=(--classify) ;;
              *) args+=("-$opt") ;;
            esac
          done
          ;;
        *)
          args+=("$arg")
          ;;
      esac
    done

    # Match GNU ls behavior: if -d is passed with no paths, list '.'
    if (( has_d )) && [[ -z "${args[(r)^-*]}" ]]; then
      args+=(".")
    fi

    command eza "${eza_opts[@]}" "${args[@]}"
  }

  alias ll='ls -l --git'
  alias la='ls -la --git'
  alias l='ls -l'
  alias lsa='ls -lah --git'
  alias lsd='ls -lD'
  alias lt='command eza --tree --level=2 --icons=auto --group-directories-first'
fi
