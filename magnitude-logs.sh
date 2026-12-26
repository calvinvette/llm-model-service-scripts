#!/bin/bash
set -eu
exec tail -n 40 -F "$HOME/.magnitude/logs/service.log" "$HOME/.magnitude/logs/inference.log"
