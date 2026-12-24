#!/usr/bin/env bash

# Get the docker compose file
if [ -f litellm-docker-compose.yml ]; then
  echo "Downloading container compose file (LiteLLM, PostGresDB, Prometheus)"
  curl -o litellm-docker-compose.yml https://raw.githubusercontent.com/BerriAI/litellm/main/docker-compose.yml
fi

if ! grep LITELLM_MASTER_KEY .env; then
  # Add the master key - you can change this after setup
  echo "Adding generated master key"
  MASTER_KEY_GEN=$(curl https://dinopass.com/password/strong)
  echo "LITELLM_MASTER_KEY=\"sk-${MASter_KEY_GEN}\"" >> .env
fi

if ! grep LITELLM_SALT_KEY .env; then
  # Add the litellm salt key — cannot be changed after adding a model
  # Used to encrypt/decrypt your LLM API key credentials
  # Generate a strong random value: https://1password.com/password-generator/
  echo "Adding generated salt"
  SALT_GEN=$(curl https://dinopass.com/password/strong)
  echo "LITELLM_SALT_KEY=\"salt-${SALT_GEN}\"" >> .env
fi
