#!/usr/bin/env bash
set -euo pipefail
exec sudo journalctl -u nari-llama.service -n 50 -f "$@"
