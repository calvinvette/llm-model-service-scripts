#!/usr/bin/env bash
set -euo pipefail
exec sudo journalctl -u llama-server-qwen4.service -n 50 -f "$@"
