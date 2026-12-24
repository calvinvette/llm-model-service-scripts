#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVER_BINARY="${SERVER_BINARY:-${PROJECT_DIR}/bin/ninfer-serve}"
MODEL="${PROJECT_DIR}/qwen3_8_27b_v1/qwen3_8_27b.ninfer"
LOG_DIR="/var/log/ninfer-qwen38-27b"
PID_FILE="/run/ninfer-qwen38-27b.pid"

export PATH="${PROJECT_DIR}/bin:${PATH}"

cd "${PROJECT_DIR}"

if [[ ! -x "${SERVER_BINARY}" ]]; then
    echo "ninfer-serve is not executable: ${SERVER_BINARY}" >&2
    exit 1
fi

if [[ ! -f "${MODEL}" ]]; then
    echo "NInfer artifact is missing: ${MODEL}" >&2
    exit 1
fi

sudo install -d -o root -g adm -m 0770 "${LOG_DIR}"

if sudo test -s "${PID_FILE}"; then
    existing_pid="$(sudo cat "${PID_FILE}")"
    if [[ "${existing_pid}" =~ ^[0-9]+$ ]] && sudo kill -0 "${existing_pid}" 2>/dev/null && \
       ps -p "${existing_pid}" -o args= | grep -Fq "${SERVER_BINARY}"; then
        echo "NInfer Qwen3.8-27B server is already running (PID ${existing_pid})." >&2
        exit 1
    fi
    sudo rm -f "${PID_FILE}"
fi

LD_LIBRARY_PATH="${PROJECT_DIR}/lib/ninfer${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}" \
    "${SERVER_BINARY}" "${MODEL}" \
    --host 0.0.0.0 \
    --port 8080 \
    --max-context 32768 \
    --kv-capacity 32768 \
    --max-concurrency 1 \
    --kv-dtype int8 \
    --spec mtp \
    --draft-tokens 3 \
    --host-kv-mib 6044 \
    --lm-head-draft \
    >> "${LOG_DIR}/ninfer-server.log" \
    2>> "${LOG_DIR}/ninfer-server.err" &

server_pid=$!
printf '%s\n' "${server_pid}" | sudo tee "${PID_FILE}" > /dev/null
echo "NInfer Qwen3.8-27B server started (PID ${server_pid})."

