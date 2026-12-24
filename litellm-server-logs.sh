#!/usr/bin/env bash

cd ~/models/litellm/ 
#podman compose -f litellm-container-compose.yml start 
podman compose -f litellm-container-compose.yml logs -f
