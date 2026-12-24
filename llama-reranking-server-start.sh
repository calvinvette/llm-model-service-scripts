llama-server \
  -m /home/calvin/models/Qwen3-Reranker-0.6B-GGUF/Qwen3-Reranker-0.6B-Q6_K.gguf \
  --embedding \
  --reranking \
  --pooling rank \
  --host 0.0.0.0 \
  --port 1704 \
  -ngl 99
