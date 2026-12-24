#!/usr/bin/env bash
set -euo pipefail

unit=ista-daslab-q38-27b.service
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
server="$HOME/workspace/nari-llama.cpp/build-jetson-sm87/bin/llama-server"
model_dir="${ISTA_MODEL_DIR:-$project_dir/strata-orin-validation/ISTA-DASLab-IQ3_S-GGUF}"
quant="${ISTA_QUANT:-IQ3_S}"
mtp_size="${ISTA_MTP_SIZE:-4}"
mtp_model="${ISTA_MTP_MODEL:-embedded}"
mode=start

fail() { printf '%s\n' "$*" >&2; exit 1; }

while (( $# )); do
    case "$1" in
        --model-dir|--quant|--mtp-size|--mtp-model)
            (( $# >= 2 )) && [[ -n "$2" && "$2" != --* ]] || fail "$1 requires a value"
            case "$1" in
                --model-dir) model_dir="$2" ;;
                --quant) quant="$2" ;;
                --mtp-size) mtp_size="$2" ;;
                --mtp-model) mtp_model="$2" ;;
            esac
            shift 2 ;;
        --print-command) mode=print; shift ;;
        --foreground) mode=foreground; shift ;;
        -h|--help)
            cat <<'HELP'
Usage: ista-daslab-q38-27b-start.sh [options]
  --model-dir DIR     ISTA_MODEL_DIR, defaults to the local ISTA-DASLab IQ3_S directory
  --quant QUANT       ISTA_QUANT, defaults to IQ3_S
  --mtp-size N        ISTA_MTP_SIZE, defaults to 4; 0 disables MTP
  --mtp-model MODEL   ISTA_MTP_MODEL, defaults to embedded; otherwise a GGUF path
  --print-command     Validate and print the command without starting the service

The model filename is Qwen3.8-27B-GSQ-RCO-<QUANT>-mtp.gguf.
Command-line options override environment variables.
The service listens on 127.0.0.1:8080.
HELP
            exit 0 ;;
        *) fail "Unknown option: $1" ;;
    esac
done

[[ "$quant" =~ ^[[:alnum:]_]+$ ]] || fail "Invalid quant: $quant"
[[ "$mtp_size" =~ ^(0|[1-9][0-9]*)$ ]] || fail "MTP size must be a non-negative integer"
[[ -x "$server" ]] || fail "Server binary is not executable: $server"
model_dir="$(realpath -e -- "$model_dir")"
model="$model_dir/Qwen3.8-27B-GSQ-RCO-${quant}-mtp.gguf"
[[ -f "$model" && -r "$model" ]] || fail "Model is not readable: $model"

args=(-m "$model" --alias ista-daslab-q38-27b --host 127.0.0.1 --port 8080 -np 1 -c 4096
      -ngl 99 -b 2048 -ub 512 -fa on -ctk bf16 -ctv bf16)
if [[ "$mtp_size" == 0 ]]; then
    args+=(--spec-type none)
else
    args+=(--spec-type draft-mtp --spec-draft-n-max "$mtp_size")
    if [[ "$mtp_model" != embedded ]]; then
        mtp_model="$(realpath -e -- "$mtp_model")"
        [[ -f "$mtp_model" && -r "$mtp_model" ]] || fail "MTP model is not readable: $mtp_model"
        args+=(--spec-draft-model "$mtp_model")
    fi
fi

case "$mode" in
    print) printf '%q ' "$server" "${args[@]}"; printf '\n'; exit 0 ;;
    foreground) exec "$server" "${args[@]}" ;;
esac

if systemctl is-active --quiet "$unit"; then
    fail "$unit is already active. Stop it before applying new settings."
fi

# Encode values for systemd's EnvironmentFile syntax.
write_setting() {
    local key="$1" value="$2"
    [[ "$value" != *$'\n'* && "$value" != *$'\r'* ]] || fail "$key contains a newline"
    value="${value//\\/\\\\}"
    value="${value//\"/\\\"}"
    printf '%s="%s"\n' "$key" "$value"
}

settings="$(
    write_setting ISTA_MODEL_DIR "$model_dir"
    write_setting ISTA_QUANT "$quant"
    write_setting ISTA_MTP_SIZE "$mtp_size"
    write_setting ISTA_MTP_MODEL "$mtp_model"
)"
printf '%s\n' "$settings" | sudo tee /run/ista-daslab-q38-27b.env >/dev/null
sudo systemctl start "$unit"
