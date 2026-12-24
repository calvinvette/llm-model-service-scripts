#!/usr/bin/env bash

PROJECT_DIR=`pwd` # Should be ~/models for now
#LITELLM_DIR=~/workspace/litellm
LITELLM_DIR=~/models/litellm
PATH=${PROJECT_DIR}/bin:$PATH


cd ${LITELLM_DIR}

podman compose -f litellm-container-compose.yml stop


