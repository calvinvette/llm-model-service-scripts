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

## Model services

Run controllers as the model owner from `~/models/scripts`. For example,

```bash
./llama-server-svc command --no-lora
./llama-server-svc start --no-lora
./llama-server-svc status
./llama-server-svc logs -f
./llama-server-svc stop
```

Each controller also supports `restart`, `service show`, `service install`, and
`completions`. Use `--help` for model options. Installation reloads systemd
without enabling or starting the unit. Start and restart install missing units
and migrate units that still reference the old foreground scripts. Run
`service install` before rebooting if those old units are enabled.

Use `service enable` to install a missing unit and enable automatic startup.
System units start at boot and user units normally start at login.
`service disable` removes automatic startup. Neither changes the current running state.

| Controller | Scope | Endpoint or usage |
| --- | --- | --- |
| `ista-daslab-svc` | system | 127.0.0.1:8080, unit `ista-daslab-q38-27b` |
| `nari-llama-svc` | system | 127.0.0.1:8080 |
| `llama-server-svc` | system | 0.0.0.0:1701, preset router |
| `llama-server-qwen4-svc` | system | 0.0.0.0:1701, [Qwen4 options](llama-server-qwen4-usage.md) |
| `llama-embedding-svc` | user | 0.0.0.0:1703 |
| `llama-reranking-svc` | user | 0.0.0.0:1704 |
| `ninfer-qwen36-35b-a3b-svc` | user | 0.0.0.0:8080 |
| `ninfer-qwen38-27b-svc` | user | 0.0.0.0:8080 |
| `litellm-svc` | user | Podman Compose with the user Podman socket |
| `magnitude-svc` | user | `start --qwen4` or `start MODEL`, unit `magnitude-local` |

Stop servers sharing a port before switching. Stop any manually launched
embedding, reranking or NInfer process before the first managed start.
NInfer logs are filtered by user unit across accessible journals. LiteLLM reads Compose logs and Magnitude
reads its service and inference logs. Use `logs -f` to follow output.
