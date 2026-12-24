#!/usr/bin/env bash
set -euo pipefail

mkdir -p ~/models

#python3 -m pip install -U huggingface_hub

#huggingface-cli download Qwen/Qwen3-4B-GGUF qwen3-4b-q4_k_m.gguf --local-dir models/qwen3-4b
#https://huggingface.co/Qwen/Qwen3-4B-GGUF/resolve/main/Qwen3-4B-Q4_K_M.gguf
# hf download Qwen/Qwen3-4B-GGUF Qwen3-4B-Q4_K_M.gguf --local-dir models/Qwen3-4B-Q4_K_M.gguf

# Let's grab 3.5 with MTP, both 4B and 9B
hf download unsloth/Qwen3.5-4B-MTP-GGUF Qwen3.5-4B-Q4_K_M.gguf --local-dir ~/models/Qwen3.5-4B-Q4_K_M.gguf
hf download unsloth/Qwen3.5-9B-MTP-GGUF Qwen3.5-9B-Q4_K_M.gguf --local-dir ~/models/Qwen3.5-9B-Q4_K_M.gguf

#huggingface-cli download Qwen/Qwen3-Embedding-0.6B --local-dir models/qwen3-embedding-0.6b
#hf download Qwen/Qwen3-Embedding-0.6B --local-dir models/qwen3-embedding-0.6b
hf download Qwen/Qwen3-Embedding-0.6B-GGUF Qwen3-Embedding-0.6B-Q8_0.gguf --local-dir ~/models/Qwen3-Embedding-0.6B-Q8_0.gguf

#huggingface-cli download Qwen/Qwen3-Reranker-0.6B --local-dir models/qwen3-reranker-0.6b
#hf download Qwen/Qwen3-Reranker-0.6B --local-dir models/qwen3-reranker-0.6b
hf download Mungert/Qwen3-Reranker-0.6B-GGUF Qwen3-Reranker-0.6B-q4_k_m.gguf --local-dir ~/models/Qwen3-Reranker-0.6B-GGUF

# Download Qwen4 35B-A3 MOE with vision projector
hf download unsloth/Qwen4-35B-A3B-GGUF \
  --include "UD-Q4_K_XL/*" "mmproj-BF16.gguf" \
  --local-dir ~/models/Qwen3-Reranker-0.6B-GGUF
