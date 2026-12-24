#!/usr/bin/env bash
set -euo pipefail

unit=llama-server.service
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
server="$project_dir/bin/llama-server"
lora="${LLAMA_SERVER_LORA-$HOME/models/Qwen3.8-27B-opencode-lora-F16.gguf}"
mode=start

fail() { printf '%s\n' "$*" >&2; exit 1; }

while (( $# )); do
    case "$1" in
        --lora)
            (( $# >= 2 )) && [[ -n "$2" && "$2" != --* ]] || fail "$1 requires a value"
            lora="$2"; shift 2 ;;
        --no-lora) lora=; shift ;;
        --print-command) mode=print; shift ;;
        --foreground) mode=foreground; shift ;;
        -h|--help)
            cat <<'HELP'
Usage: llama-server-start.sh [options]
  --lora FILE       LLAMA_SERVER_LORA, defaults to ~/models/Qwen3.8-27B-opencode-lora-F16.gguf
  --no-lora         Disable the LoRA adapter
  --foreground      Run the server directly
  --print-command   Validate and print the command without starting the service

Command-line options override environment variables.
The preset file is llama-server.ini and the service listens on 0.0.0.0:1701.
HELP
            exit 0 ;;
        *) fail "Unknown option: $1" ;;
    esac
done

[[ -x "$server" ]] || fail "Server binary is not executable: $server"
[[ -r "$project_dir/llama-server.ini" ]] || fail "Preset file is not readable: $project_dir/llama-server.ini"
args=(--models-preset "$project_dir/llama-server.ini" --kv-unified
      --chat-template-kwargs '{"enable_thinking":false}' --host 0.0.0.0 --port 1701)
if [[ -n "$lora" ]]; then
    lora="$(realpath -e -- "$lora")"
    [[ -f "$lora" && -r "$lora" ]] || fail "LoRA adapter is not readable: $lora"
    args+=(--lora "$lora")
fi

case "$mode" in
    print) printf '%q ' "$server" "${args[@]}"; printf '\n'; exit 0 ;;
    foreground) cd "$project_dir"; exec "$server" "${args[@]}" ;;
esac

if systemctl is-active --quiet "$unit"; then
    fail "$unit is already active. Stop it before applying new settings."
fi

value="${lora//\\/\\\\}"
value="${value//\"/\\\"}"
[[ "$value" != *$'\n'* && "$value" != *$'\r'* ]] || fail "LLAMA_SERVER_LORA contains a newline"
printf 'LLAMA_SERVER_LORA="%s"\n' "$value" | sudo tee /run/llama-server.env >/dev/null
sudo systemctl start "$unit"
