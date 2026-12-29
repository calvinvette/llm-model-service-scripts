# vLLM on orin2

The user service listens on loopback port 8083 and serves model ID `vllm`.
It runs `~/models/bin/vllm` from the virtual environment in
`~/workspace/vllm/.venv`. Keep that checkout and environment together.
The service loads local checkpoints offline. Settings persist in
`~/.config/vllm/settings.json`. Use `command` to preview a profile without
changing it. Use `restart` to apply settings to a running server.

```bash
cd ~/models/scripts
./vllm-svc config
./vllm-svc command --loops 1 --spec mtp
./vllm-svc command --loops 1 --spec dflash2
./vllm-svc command --loops 2 --spec off
./vllm-svc start
./vllm-svc logs -f
./vllm-svc stats
./vllm-svc stop
```

The default AWQ model needs about 23 GiB for non-engram tensors before
temporary buffers, context, and runtime overhead. Check available memory
before starting. Orin shares RAM between the GPU and CPU. The default
`--engram disk` reads the n-gram rows from safetensors on NVMe. The kernel
can reclaim cached rows. Experts remain resident. CPU offload uses the same
physical memory. The split GGUFs are for other runtimes.

For a smaller test, use the following commands. Restore the Qwen4 settings
after stopping the test.

```bash
cd ~/models
scripts/vllm-svc start --model "$PWD"/Qwen4-35B-A3B-GGUF_UD-Q4_K_XL/smoke-qwen3 --engram resident --gpu-memory-utilization 0.16 --spec off --loops 1
scripts/vllm-svc stop
scripts/vllm-svc config --model "$PWD"/Qwen4-35B-A3B-GGUF_UD-Q4_K_XL/awq-sym --engram disk --gpu-memory-utilization 0.9
```

## Clients

```bash
export VLLM_API_KEY="$(cat ~/.config/vllm/api-key)"
~/models/scripts/connection-doctor.sh --agent codex --model vllm
```

Add `--apply` to write the preview. The doctor reads the configured port
and context. Override with `VLLM_PORT`, `VLLM_CONTEXT`, `--base-url vllm=...`
and `--model-id vllm=...`. A URL override requires an explicit key.
For remote clients, forward port 8083 over SSH.

## Build and model references

The local package uses [main at 1b8931f42b](https://github.com/vllm-project/vllm/commit/1b8931f42b)
with matching ARM64 precompiled extensions. The following changes are included.

| Feature | Commits |
| --- | --- |
| Qwen4 MoE | [937ab3837e](https://github.com/vllm-project/vllm/pull/71659) |
| Disk-backed PLE | [b44a48cef1](https://github.com/vllm-project/vllm/pull/59958) |
| MTP shard loading | [9a36bb3be1](https://github.com/vllm-project/vllm/pull/74647) |
| DFlash2 and Speculators | [b389ac2946](https://github.com/vllm-project/vllm/pull/52816), [f79a2f5582](https://github.com/vllm-project/vllm/pull/53797) |
| Qwen4 auxiliary states | [d49ef3b98d](https://github.com/vllm-project/vllm/pull/72364) |
| GGUF moved to a plugin | [6635279d8a](https://github.com/vllm-project/vllm/pull/39612) |

The [AWQ checkpoint](https://huggingface.co/Ar4ikov/Qwen4-35B-A3B-AWQ-INT4-W4A16-SYM-ngram-FP8)
includes its own MTP head. The [DFlash2 draft](https://huggingface.co/RedHatAI/Qwen4-35B-A3B-speculator.dflash2)
uses seven proposals and hc_mix. These are separate speculative modes.
The [loop adapter](https://huggingface.co/sliderforthewin/Looped-Qwen4-35B-A3B)
uses the [external plugin](https://github.com/jasontitus/loopedqwen/tree/8ae0e7464fd3bec1e6f11b1c65f3a4c4cc277800/vllm_looped_qwen38)
under `~/.config/vllm/loop-plugin` only for two or three passes.
The launcher keeps speculation off for these experimental runs.
