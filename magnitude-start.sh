#!/bin/bash
set -eu
cli="$HOME/models/bin/magnitude"
if ! systemctl --user is-active --quiet magnitude-local.service; then
  systemd-run --user --unit=magnitude-local --collect --setenv=CUDA_VISIBLE_DEVICES= --setenv="MAGNITUDE_ICN_PATH=$HOME/models/bin/.magnitude/inference/installation.json" "$cli" serve
fi
for ((i=0;i<90;i++)); do
  if "$cli" models list >/dev/null 2>&1; then
    if (( $# )); then exec "$cli" models load "$@"; fi
    exec "$cli" status
  fi
  systemctl --user is-active --quiet magnitude-local.service || break
  sleep 1
done
echo 'Magnitude unavailable. Check ~/models/scripts/magnitude-logs.sh' >&2
exit 1
