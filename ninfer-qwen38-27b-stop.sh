#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVER_BINARY="${SERVER_BINARY:-${PROJECT_DIR}/bin/ninfer-serve}"
PID_FILE="/run/ninfer-qwen38-27b.pid"

export PATH="${PROJECT_DIR}/bin:${PATH}"

cd "${PROJECT_DIR}"

if ! sudo test -s "${PID_FILE}"; then
    echo "NInfer Qwen3.8-27B server is not running (no PID file)."
    exit 0
fi

server_pid="$(sudo cat "${PID_FILE}")"
if [[ ! "${server_pid}" =~ ^[0-9]+$ ]]; then
    echo "Invalid PID file: ${PID_FILE}" >&2
    exit 1
fi

if ! sudo kill -0 "${server_pid}" 2>/dev/null; then
    sudo rm -f "${PID_FILE}"
    echo "Removed stale NInfer Qwen3.8-27B PID file."
    exit 0
fi

if ! ps -p "${server_pid}" -o args= | grep -Fq "${SERVER_BINARY}"; then
    echo "Refusing to signal PID ${server_pid}: it is not this NInfer server." >&2
    exit 1
fi

sudo kill -TERM "${server_pid}"
for _ in {1..20}; do
    if ! sudo kill -0 "${server_pid}" 2>/dev/null; then
        sudo rm -f "${PID_FILE}"
        echo "NInfer Qwen3.8-27B server stopped."
        exit 0
    fi
    sleep 0.5
done

echo "NInfer Qwen3.8-27B server did not exit after 10 seconds; sending SIGKILL." >&2
sudo kill -KILL "${server_pid}"
sudo rm -f "${PID_FILE}"
