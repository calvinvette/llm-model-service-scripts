#!/usr/bin/env bash

mkdir -p ~/models/dory 

hf download nvidia/NVIDIA-Nemotron-Labs-Dory2.0-4B-GGUF NVIDIA-Nemotron-Labs-Dory2.0-4B-BF16.gguf --local-dir ~/models/dory 

~/models/bin/llama-server \
	-m ~/models/dory/NVIDIA-Nemotron-Labs-Dory2.0-4B-BF16.gguf \
	-ngl 999 \
	-ctx-size 131072 \
	--temp 1.0 \
	--top-p 0.95 \
	--override-kv "dory2.num_loops=int:3"

