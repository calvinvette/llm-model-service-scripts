#!/usr/bin/env bash
set -euo pipefail

unit=llama-server-qwen4.service
env_file=/run/llama-server-qwen4.env
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
server="$project_dir/bin/llama-server"
model_dir="${LLAMA_SERVER_QWEN4_MODEL_DIR:-$project_dir/Qwen4-35B-A3B-GGUF_UD-Q4_K_XL}"
variant="${QWEN4_VARIANT:-ud-q4}"
spec="${QWEN4_SPEC:-dflash2}"
cache="${QWEN4_CACHE_MIB:-auto}"
reserve="${QWEN4_RESERVE_MIB:-1536}"
export LLAMA_MOE_CACHE_DIRECT_IO=1
mmproj="${LLAMA_SERVER_QWEN4_MMPROJ-}"
agent_lora="${AGENTIC_LORA_MODEL-}"
looping_lora="${LOOPING_LORA_MODEL-}"
mode=start

fail() { printf '%s\n' "$*" >&2; exit 1; }

while (( $# )); do
    case "$1" in
        --variant|--spec|--cache-mib|--reserve-mib)
            (( $# >= 2 )) || fail "$1 requires a value"
            case "$1" in
                --variant) variant="$2" ;;
                --spec) spec="$2" ;;
                --cache-mib) cache="$2" ;;
                --reserve-mib) reserve="$2" ;;
            esac
            shift 2 ;;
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
  --variant NAME       ud-q4 (default), ista-iq3, ista-q4 or ud-original
  --spec MODE          dflash2 (Q8, default), dflash2-q4, mtp, mtp-q8 or none
  --cache-mib SIZE     auto (default) or a positive MiB count for expert weights
  --reserve-mib SIZE   Free memory target for automatic sizing (default 1536)
  --agent-lora FILE    AGENTIC_LORA_MODEL; no adapter by default
  --looping-lora FILE  GGUF LoRA only. Does not enable layer recurrence.
  --no-agent-lora      Disable the agent adapter
  --no-looping-lora    Disable the looping adapter
  --mmproj FILE        Enable multimodal projector (default: disabled)
  --no-mmproj          Disable the multimodal projector
  --start              Start the llama-server-qwen4.service (default)
  --foreground         Run the server directly
  --print-command      Validate and print the command without starting it

The server listens on 0.0.0.0:1701 with a 65536-token context; mmproj is off by default.
Command-line adapter options override their environment variables. The service
loads the selected adapters from /run/llama-server-qwen4.env.
HELP
            exit 0 ;;
        *) fail "Unknown option: $1" ;;
    esac
done

case "$variant" in
    ud-q4|ud-original)
        base="$model_dir"
        if [[ "$variant" == ud-q4 ]]; then base="$base/current"; fi
        model="$base/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf" ;;
    ista-iq3|ista-q4)
        quant=IQ3_S
        if [[ "$variant" == ista-q4 ]]; then quant=Q4_K_S; fi
        model="$project_dir/ISTA/Qwen4-35B-A3B-GSQ-RCO-$quant-00001-of-00002.gguf" ;;
    *) fail "Invalid variant: $variant" ;;
esac

[[ -x "$server" ]] || fail "Server binary is not executable: $server"
[[ -r "$model" ]] || fail "Model shard is not readable: $model"
[[ -r "${model%00001-of-00002.gguf}00002-of-00002.gguf" ]] || fail "Model shard 2 is missing"
if [[ -n "$mmproj" ]]; then
    mmproj="$(realpath -e -- "$mmproj")"
    [[ -f "$mmproj" && -r "$mmproj" ]] || fail "Multimodal projector is not readable: $mmproj"
fi

[[ "$reserve" =~ ^[1-9][0-9]*$ ]] || fail "Invalid reserve: $reserve"
args=(-m "$model" --load-mode mmap --lazy-mode on --cpu-moe --fit off
      --moe-cache-cpu-share 0 --fit-target "$reserve"
      -fa on --jinja -c 65536 --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.01 --presence-penalty 1.5
      --cache-type-k q8_0 --cache-type-v q8_0 --kv-unified --parallel 1
      --batch-size 256 --ubatch-size 64
      --alias qwen4-35b-a3b --host 0.0.0.0 --port 1701)
if [[ "$cache" == auto ]]; then
    # Orin shares RAM with CUDA. Reserve space for dense weights, KV, draft and compute buffers.
    available=$(awk '/^MemAvailable:/ {print int($2 / 1024)}' /proc/meminfo)
    overhead=5632
    if [[ "$spec" == mtp-q8 ]]; then overhead=$((overhead + 2048)); fi
    if [[ -n "$mmproj" ]]; then overhead=$((overhead + 1536)); fi
    budget=$(( (available - overhead - reserve) / 128 * 128 ))
    (( budget >= 256 )) || fail "Only $available MiB available. Free RAM or set --cache-mib explicitly."
    args+=(--moe-cache-mib "$budget")
elif [[ "$cache" =~ ^[1-9][0-9]*$ ]]; then
    args+=(--moe-cache-mib "$cache")
else
    fail "Invalid cache: $cache"
fi

draft=
case "$spec" in
    dflash2|dflash2-q4)
        quant=Q8_0
        if [[ "$spec" == dflash2-q4 ]]; then quant=Q4_K_M; fi
        draft="$model_dir/MTP/dflash-Qwen4-35B-A3B-$quant.gguf"
        args+=(--spec-type draft-dflash2 --spec-draft-n-max 7) ;;
    mtp|mtp-q8)
        if [[ "$spec" == mtp-q8 ]]; then draft="$model_dir/current/MTP/mtp-Qwen4-35B-A3B-Q8_0.gguf"; fi
        args+=(--spec-type draft-mtp --spec-draft-n-max 1) ;;
    none) args+=(--spec-type none) ;;
    *) fail "Invalid speculative mode: $spec" ;;
esac
if [[ -n "$draft" ]]; then
    [[ -s "$draft" && -r "$draft" ]] || fail "Missing draft: $draft"
    args+=(-md "$draft")
fi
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
        printf '%q ' env LLAMA_MOE_CACHE_DIRECT_IO=1 "$server" "${args[@]}"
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
    write_setting QWEN4_VARIANT "$variant"
    write_setting QWEN4_SPEC "$spec"
    write_setting QWEN4_CACHE_MIB "$cache"
    write_setting QWEN4_RESERVE_MIB "$reserve"
    write_setting LLAMA_SERVER_QWEN4_MODEL_DIR "$model_dir"
    write_setting LLAMA_SERVER_QWEN4_MMPROJ "$mmproj"
    write_setting AGENTIC_LORA_MODEL "$agent_lora"
    write_setting LOOPING_LORA_MODEL "$looping_lora"
)"
printf '%s\n' "$settings" | sudo tee "$env_file" >/dev/null
sudo systemctl start "$unit"
