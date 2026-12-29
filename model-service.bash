# Shared lifecycle for the model controllers. Source after setting unit and description.
self=$(realpath "$0")
project_dir=$(dirname "$(dirname "$self")")
ctl=(systemctl --user)
# Include user units stored in the system journal.
journal=(journalctl --user-unit="$unit")
unit_path="$HOME/.config/systemd/user/$unit"
target=default.target
if [[ ${system_unit:-no} == yes ]]; then
    ctl=(sudo systemctl)
    journal=(sudo journalctl -u "$unit")
    unit_path="/etc/systemd/system/$unit"
    target=multi-user.target
    env_file="/run/${unit%.service}.env"
fi

emit_unit() {
    cat <<EOF
[Unit]
Description=$description
After=network.target
${dependencies:-}
[Service]
Type=${service_type:-exec}
WorkingDirectory=$project_dir
ExecStart="$self" _serve
TimeoutStopSec=60
EOF
    if [[ ${system_unit:-no} == yes ]]; then
        echo "User=$(id -un)"
        echo "Group=$(id -gn)"
        echo "EnvironmentFile=-$env_file"
    fi
    if declare -F service_options >/dev/null; then service_options; fi
    printf '\n[Install]\nWantedBy=%s\n' "$target"
}

install_unit() {
    if [[ ${system_unit:-no} == yes ]]; then
        emit_unit | sudo tee "$unit_path" >/dev/null
    else
        mkdir -p "$(dirname "$unit_path")"
        emit_unit >"$unit_path"
    fi
    "${ctl[@]}" daemon-reload
}

write_setting() {
    local key="$1" value="$2"
    [[ "$value" != *$'\n'* && "$value" != *$'\r'* ]] || exit 1
    value="${value//\\/\\\\}"
    value="${value//\"/\\\"}"
    printf '%s="%s"\n' "$key" "$value"
}

ensure_unit() {
    # Migrate the former system units, leaving other local customizations alone.
    if [[ ! -f $unit_path ]] || grep -Fq "/${unit%.service}-start.sh --foreground" "$unit_path"; then
        install_unit
    fi
}

launch() {
    if [[ $action == command ]]; then printf '%q ' "$@"; echo; exit; fi
    if [[ $action == _serve ]]; then cd "$project_dir"; exec "$@"; fi
    if [[ $action == start && ${system_unit:-no} == yes ]] && systemctl is-active --quiet "$unit"; then
        echo "$unit is already active. Use restart to apply changes." >&2
        exit 1
    fi
    ensure_unit
    if declare -F settings >/dev/null; then settings | sudo tee "$env_file" >/dev/null; fi
    "${ctl[@]}" "$action" "$unit"
}

usage() {
    echo "Usage: ${self##*/} {start|restart|stop|status|logs [-f]|command|service [show|install|enable|disable]|completions}"
    echo "$description"
    echo "${extra_help:-}"
}

action=${1:-help}
if (( $# )); then shift; fi
case "$action" in
    service)
        case "$*" in
            ''|show) emit_unit ;;
            install) install_unit ;;
            enable) ensure_unit; exec "${ctl[@]}" enable "$unit" ;;
            disable) exec "${ctl[@]}" disable "$unit" ;;
            *) usage >&2; exit 2 ;;
        esac
        exit ;;
    stop|status)
        (( $# == 0 )) || exit 2
        if [[ $action == stop ]] && declare -F service_stop >/dev/null; then service_stop; exit; fi
        exec "${ctl[@]}" "$action" "$unit" ;;
    logs)
        if declare -F service_logs >/dev/null; then service_logs "$@"; exit; fi
        exec "${journal[@]}" -n 100 "$@" ;;
    completions)
        echo "complete -W 'start restart stop status logs command service completions' ${self##*/}"
        exit ;;
    help|-h|--help)
        usage
        if [[ ${system_unit:-no} == yes ]]; then set -- --help; else exit; fi ;;
    start|restart|command|_serve) ;;
    *) usage >&2; exit 2 ;;
esac
