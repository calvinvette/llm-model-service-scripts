#!/usr/bin/env bash
set -euo pipefail

LOG_FILE="/var/log/ninfer-qwen38-27b/ninfer-server.err"
LEGACY_LOG_FILE="/var/log/ninfer-server/ninfer-server.err"

if [[ ! -e "${LOG_FILE}" && -e "${LEGACY_LOG_FILE}" ]]; then
    LOG_FILE="${LEGACY_LOG_FILE}"
fi

tail -F "${LOG_FILE}"
