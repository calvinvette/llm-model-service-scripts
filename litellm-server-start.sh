#!/usr/bin/env bash

PROJECT_DIR=`pwd` # Should be ~/models for now
#LITELLM_DIR=~/workspace/litellm
LITELLM_DIR=~/models/litellm
PATH=${PROJECT_DIR}/bin:$PATH


cd ${LITELLM_DIR}
#litellm --config ${PROJECT_DIR}/litellm-config.yaml --host 0.0.0.0 --port 1702

# Check if the process is running using pgrep
if ! pgrep -f "podman system service" > /dev/null; then
    echo "Starting podman system service..."
    mkdir -p /run/user/1000/podman
    
    # Run in background and save the Process ID (PID)
    podman system service --time=0 unix:///run/user/1000/podman/podman.sock &
    
    # Wait a brief moment to ensure the socket is actively listening before compose tries to connect
    sleep 2
else
    echo "podman system service is already running."
fi

# Bring up litellm
# /home/calvin/workspace/litellm/config.yamlis linked to ~/models/litellm-config.yaml
# and the compose reads it in from the CWD of the docker-compose.yml
cd ${LITELLM_DIR}
# Supposedly "compose up -d" does the equivalent of the if/else block
podman compose -f litellm-container-compose.yml up -d


