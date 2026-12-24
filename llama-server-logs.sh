#!/usr/bin/env bash
set -euo pipefail
exec sudo journalctl -u llama-server.service -n 50 -f "$@"
