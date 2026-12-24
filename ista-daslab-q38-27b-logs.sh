#!/usr/bin/env bash
set -euo pipefail
exec sudo journalctl -u ista-daslab-q38-27b.service -n 50 -f "$@"
