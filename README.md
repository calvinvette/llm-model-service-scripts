# Scripts

Project-local operational scripts live here. They should be safe to run from the repository root and should not modify source iMessage databases or attachments.

## `download_models.sh`

Downloads the default local model set into `models/` using the Hugging Face `hf` CLI:

- Qwen3 4B GGUF chat fallback
- Qwen3.5 4B MTP GGUF default chat model
- Qwen3.5 9B MTP GGUF optional larger chat model
- Qwen3 embedding model
- Qwen3 reranker model

Run:

```bash
scripts/download_models.sh
```

## `llama-server-start.sh`

Starts a local `llama-server` OpenAI-compatible endpoint for Qwen3.5 4B MTP on `127.0.0.1:1701`.

Run:

```bash
scripts/llama-server-start.sh
```

The API layer should treat this as one possible LLM backend, not as a hard dependency. Model providers must remain configurable via environment variables, config files, and command-line arguments.
