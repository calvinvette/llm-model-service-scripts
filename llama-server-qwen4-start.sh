#!/usr/bin/env bash
set -euo pipefail

unit=llama-server-qwen4.service
env_file=/run/llama-server-qwen4.env
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
server="$project_dir/bin/llama-server"
model_dir="${LLAMA_SERVER_QWEN4_MODEL_DIR:-$project_dir/Qwen4-35B-A3B-GGUF_UD-Q4_K_XL}"
model="$model_dir/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf"
mmproj="${LLAMA_SERVER_QWEN4_MMPROJ-}"
agent_lora="${AGENTIC_LORA_MODEL-}"
looping_lora="${LOOPING_LORA_MODEL-}"
mode=start

fail() { printf '%s\n' "$*" >&2; exit 1; }

while (( $# )); do
    case "$1" in
        --agent-lora|--looping-lora)
            (( $# >= 2 )) && [[ -n "$2" && "$2" != --* ]] || fail "$1 requires a value"
            if [[ "$1" == --agent-lora ]]; then agent_lora="$2"; else looping_lora="$2"; fi
            shift 2 ;;
        --no-agent-lora) agent_lora=; shift ;;
        --no-looping-lora) looping_lora=; shift ;;
        --mmproj)
            (( $# >= 2 )) && [[ -n "$2" && "$2" != --* ]] || fail "$1 requires a value"
            mmproj="$2"
            shift 2 ;;
        --no-mmproj) mmproj=; shift ;;
        --start) mode=start; shift ;;
        --print-command) mode=print; shift ;;
        --foreground) mode=foreground; shift ;;
        -h|--help)
            cat <<'HELP'
Usage: llama-server-qwen4-start.sh [options]
  --agent-lora FILE    AGENTIC_LORA_MODEL; no adapter by default
  --looping-lora FILE  LOOPING_LORA_MODEL; no adapter by default
  --no-agent-lora      Disable the agent adapter
  --no-looping-lora    Disable the looping adapter
  --mmproj FILE        Enable multimodal projector (default: disabled)
  --no-mmproj          Disable the multimodal projector
  --start              Start the llama-server-qwen4.service (default)
  --foreground         Run the server directly
  --print-command      Validate and print the command without starting it

The server listens on 0.0.0.0:1701 with a 16384-token context; mmproj is off by default.
Command-line adapter options override their environment variables. The service
loads the selected adapters from /run/llama-server-qwen4.env.
HELP
            exit 0 ;;
        *) fail "Unknown option: $1" ;;
    esac
done

[[ -x "$server" ]] || fail "Server binary is not executable: $server"
[[ -r "$model" ]] || fail "Model shard is not readable: $model"
[[ -r "${model%00001-of-00002.gguf}00002-of-00002.gguf" ]] || fail "Model shard 2 is missing"
if [[ -n "$mmproj" ]]; then
    mmproj="$(realpath -e -- "$mmproj")"
    [[ -f "$mmproj" && -r "$mmproj" ]] || fail "Multimodal projector is not readable: $mmproj"
fi

# Defaults match the repeated 16K no-mmproj benchmark configuration.

# Bumping presence-penalty to 1.5 and min-p to 0.01 (Unsloth recco, 4 Dec 2026)
# Try: ngram on NVME with no mmap 
# ("--load-mode none --lazy-mode off")
# MoE cache --moe-cache-cpu-share 0.0 --cpu-moe  --moe-cache-mib 14336
# "--fit off"???
args=(-m "$model" --load-mode mmap --lazy-mode on
      -ot per_layer_token_embd=CPU --spec-type draft-mtp --spec-draft-n-max 1
      -ngl 99 -fa on --jinja -c 16384 --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.01 --presence-penalty 1.5
      --cache-type-k q8_0 --cache-type-v q8_0 --kv-unified --parallel 1
      --batch-size 256 --ubatch-size 64
      --alias qwen4-35b-a3b --host 0.0.0.0 --port 1701)
if [[ -n "$mmproj" ]]; then args+=(--mmproj "$mmproj"); fi

loras=()
for lora in "$agent_lora" "$looping_lora"; do
    if [[ -n "$lora" ]]; then
        lora="$(realpath -e -- "$lora")"
        [[ -f "$lora" && -r "$lora" ]] || fail "LoRA adapter is not readable: $lora"
        [[ "$lora" != *,* ]] || fail "LoRA paths cannot contain commas"
        loras+=("$lora")
    fi
done
if (( ${#loras[@]} )); then
    joined="$(IFS=,; printf '%s' "${loras[*]}")"
    args+=(--lora "$joined")
fi

case "$mode" in
    print)
        printf '%q ' "$server" "${args[@]}"
        printf '\n'
        exit 0 ;;
    foreground)
        cd "$project_dir"
        exec "$server" "${args[@]}" ;;
esac

if systemctl is-active --quiet "$unit"; then
    fail "$unit is already active. Stop it before applying new settings."
fi

write_setting() {
    local key="$1" value="$2"
    [[ "$value" != *$'\n'* && "$value" != *$'\r'* ]] || fail "$key contains a newline"
    value="${value//\\/\\\\}"
    value="${value//\"/\\\"}"
    printf '%s="%s"\n' "$key" "$value"
}

settings="$(
    write_setting LLAMA_SERVER_QWEN4_MODEL_DIR "$model_dir"
    write_setting LLAMA_SERVER_QWEN4_MMPROJ "$mmproj"
    write_setting AGENTIC_LORA_MODEL "$agent_lora"
    write_setting LOOPING_LORA_MODEL "$looping_lora"
)"
printf '%s\n' "$settings" | sudo tee "$env_file" >/dev/null
sudo systemctl start "$unit"
