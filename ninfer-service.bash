# Shared by the two NInfer JP7.2 controllers.
command_name=${self##*/}
name=${command_name%-svc}
owner=$(stat -c %U "$home")
unit=$name.service
unitfile=/etc/systemd/system/$unit
state=$home/.local/state/$name
log=$state/server.log
url=http://127.0.0.1:$port

usage() {
    echo "Usage: $command_name {start|stop|restart|status|logs [-f]|service [install]|completions}"
    echo "$model_id at $url/v1 from $model"
    if [[ $model_id == qwen4-moe ]]; then echo "Requires a Qwen4MoeForCausalLM-capable JP7.2 build."; fi
    echo 'Run as the model owner. Only system service changes use sudo.'
    echo 'Enable Bash completion with eval "$(~/models/scripts/'"$command_name"' completions)"'
}

serve() {
    umask 077
    mkdir -p "$state"
    exec 9>"$state/lock"
    flock -n 9 || { echo "NInfer $model_id is already running" >&2; exit 1; }
    if [[ -f $log ]] && (( $(stat -c %s "$log") > 16777216 )); then
        mv -f "$log" "$log.1"
    fi
    exec >>"$log" 2>&1
    echo "Starting NInfer $model_id at $(date -Is)"
    cd "$home"
    export HOME="$home"
    exec "${server_binary:-$home/models/bin/ninfer-serve-jp72}" "$model" \
        --host "${bind_host:-127.0.0.1}" --port "$port" --model-id "$model_id" \
        --max-context "${max_context:-32768}" --max-concurrency 1 "${options[@]}"
}

emit_unit() {
    cat <<EOF
[Unit]
Description=NInfer JP7.2 $model_id inference server
After=local-fs.target
RequiresMountsFor=$home
StartLimitIntervalSec=300
StartLimitBurst=3

[Service]
Type=exec
User=$owner
WorkingDirectory=$home
ExecStart=$self _serve
Restart=on-failure
RestartSec=10
KillMode=mixed
TimeoutStopSec=60
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
EOF
}

active() { systemctl "${scope[@]}" is-active --quiet "$unit"; }
listening() { curl --noproxy '*' -fsS --max-time 2 "$url/v1/models" >/dev/null 2>&1; }

healthy() {
    curl --noproxy '*' -fsS --max-time 2 "$url/v1/models" 2>/dev/null |
        python3 -c 'import json,sys; sys.exit(not any(m["id"]==sys.argv[1] for m in json.load(sys.stdin)["data"]))' "$model_id" 2>/dev/null
}

ready() {
    local deadline=$((SECONDS + 240))
    while active && (( SECONDS < deadline )); do
        if healthy && active; then echo "NInfer $model_id ready at $url/v1"; return; fi
        sleep 1
    done
    echo "NInfer $model_id failed to become ready. See $log" >&2
    tail -n 12 "$log" >&2 || :
    return 1
}

start() {
    if ! active; then
        if listening; then echo "$url is already serving another API" >&2; return 1; fi
        if [[ -f $unitfile ]]; then
            sudo systemctl start "$unit"
        else
            systemd-run --user --collect --unit="$unit" --service-type=exec \
                -p KillMode=mixed -p TimeoutStopSec=60 "$self" _serve
        fi
    fi
    ready
}

stop() {
    if [[ -f $unitfile ]]; then
        sudo systemctl stop "$unit"
    elif systemctl --user show "$unit" -p LoadState --value | grep -qx loaded; then
        systemctl --user stop "$unit"
    fi
}

install_unit() (
    tmp=
    tmp=$(mktemp -d)
    trap 'rm -f "$tmp/$unit"; rmdir "$tmp"' EXIT
    emit_unit >"$tmp/$unit"
    systemd-analyze verify "$tmp/$unit"
    sudo install -m 0644 "$tmp/$unit" "$unitfile"
    sudo systemctl daemon-reload
    sudo systemctl enable "$unit"
    if systemctl --user is-active --quiet "$unit"; then systemctl --user stop "$unit"; fi
    sudo systemctl restart "$unit"
    scope=()
    ready
)

completions() {
    local fn=_${command_name//-/_}
    echo "$fn() {"
    cat <<'EOF'
    local words=''
    case $COMP_CWORD in
        1) words='start stop restart status logs service completions help' ;;
        2) case ${COMP_WORDS[1]} in
               logs) words='-f' ;;
               service) words='install' ;;
           esac ;;
    esac
    mapfile -t COMPREPLY < <(compgen -W "$words" -- "${COMP_WORDS[COMP_CWORD]}")
}
EOF
    echo "complete -F $fn $command_name"
}

scope=(--user)
[[ ! -f $unitfile ]] || scope=()
case "$*" in
    start) start ;;
    stop) stop ;;
    restart) stop; start ;;
    status)
        if ! active; then echo "NInfer $model_id inactive"; exit 3; fi
        systemctl "${scope[@]}" show "$unit" -p MainPID -p ActiveEnterTimestamp
        if healthy; then echo "NInfer $model_id ready at $url/v1"
        else echo "NInfer $model_id running but not ready"; exit 1; fi ;;
    logs) tail -n 100 "$log" ;;
    'logs -f') tail -n 100 -F "$log" ;;
    service) emit_unit ;;
    'service install') install_unit ;;
    completions) completions ;;
    _serve) serve ;;
    ''|help|-h|--help) usage ;;
    *) usage >&2; exit 2 ;;
esac
