# Qwen4 on Orin

Built from ggml-org/llama.cpp fd36a77cf for CUDA 13.2, SM 87. Run from ~/models/scripts.

```bash
./llama-server-qwen4-start.sh --print-command
./llama-server-qwen4-start.sh --variant ud-q4 --spec dflash2
./llama-server-qwen4-logs.sh
./llama-server-qwen4-stop.sh
```

The launcher keeps the existing unauthenticated 0.0.0.0:1701 listener. Use only on a trusted network. Stop other inference servers before launching to free shared memory. Use --foreground to skip systemd.

- ud-q4 uses the updated Unsloth first shard under current/ and the bundled IQ4_NL engram. ud-original selects the old first shard.
- ista-iq3 and ista-q4 use the ISTA GSQ-RCO quantizations and a shared Q8_0 second shard. Preserve both symlinks and their target.
- --spec dflash2 uses Q8_0, dflash2-q4 uses Q4_K_M. Both use seven draft tokens. mtp uses the built-in head, mtp-q8 uses the separate Q8_0 head, and none disables drafting. Choose one.
- --cache-mib auto uses Linux MemAvailable at launch, subtracts 5632 MiB for the model and runtime plus the --reserve-mib margin (1536 by default), and rounds down to 128 MiB. A standalone Q8 MTP head reserves another 2048 MiB and mmproj reserves 1536 MiB. These are estimates. If the cache budget is under 256 MiB, free RAM before launching. --cache-mib 1024 requests a fixed 1 GiB cache. Expert misses use direct I/O and the engram uses lazy reads. The GPU and CPU share RAM.
- --looping-lora loads an ordinary GGUF LoRA. Never pass looped-qwen4-loop.gguf to this option. Actual recurrent layer passes require the external patch below.

## Revision notes

Upstream includes 5f490d7bf (extra shards), 2ed8d0971 (expert direct I/O), 0c93da0d7 and 3bc92c891 (cache fitting), 6d44fea7e (Qwen4 DFlash2), and 841b0c287 (draft memory measurement).

The [loop patch](https://github.com/internet-projects/looped-qwen4/commit/03eae8c97c8d8367b01ac14e0eeb76e4e8946503) passes git apply --check on 4066b9d. Three-way application to fd36a77cf conflicts in src/llama-context.cpp and src/models/qwen4exp.cpp. [Its documentation](https://github.com/internet-projects/looped-qwen4/blob/main/README-gguf.md) disables MTP while looping. The loop weights are under looping/Qwen4-35B-A3B/ in the Unsloth model directory. The patch is not installed.

The isolated checkout and logs are in ~/models/.llama-fd36a77cf. The previous launcher is launcher.original and the binary backup is previous/bin/ there.
