llama-server \
  -m /home/calvin/models/Qwen3-Embedding-0.6B-GGUF/Qwen3-Embedding-0.6B-Q8_0.gguf \
  --embedding \
  --pooling mean \
  --host 0.0.0.0 \
  --port 1703 \
  -ngl 99
