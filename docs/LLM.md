# Qwen3.5-4B-Artemis on a 4 GB RX 570

The RX 570 is `gfx803` (Polaris 20). Official ROCm does not support it. The practical compute path is **Vulkan**: Mesa RADV for graphics, llama.cpp's Vulkan backend for the model.

This build runs `turintech/Qwen3.5-4B-Artemis-GGUF` Q4_K_M with a **16K context**, `q8_0` KV cache, and Flash Attention at **33.26 tok/s** generation on a 4 GB card.

## Model

| Field | Value |
|---|---|
| Repository | [turintech/Qwen3.5-4B-Artemis-GGUF](https://huggingface.co/turintech/Qwen3.5-4B-Artemis-GGUF) |
| File | `Qwen3.5-4B-Artemis-Q4_K_M.gguf` |
| Size | 2,714,078,432 bytes (2.71 GB) |
| SHA-256 | `9cc4043170052b9f99e56974ec0c5c63fbae36e562da031baea3658ad6348b05` |
| License | Apache-2.0 |
| Projector | optional `mmproj-F16.gguf`, not used here |

The model card reports 3.5 GiB peak GPU memory on an NVIDIA RTX 5090 at 8K, text only, one slot. Our totals are higher because they include the Linux desktop and browser.

Do not load the vision projector on a 4 GB card. `--no-mmproj` prevents `-hf` from fetching it. With a local `-m` file the projector is not auto-loaded, but the flag is kept in the tested command to make the intent explicit.

## Build

Fedora 43 dependencies:

```bash
sudo dnf install cmake gcc-c++ git glslc glslang \
  vulkan-loader-devel spirv-tools spirv-headers-devel
```

Build:

```bash
./llm/build-llama-vulkan.sh
```

The script clones llama.cpp into `$LLM_BASE` (default `~/.local/share/rx570-llm`), configures `GGML_VULKAN=ON`, and builds `llama-cli` and `llama-server`.

Fetch the model:

```bash
./llm/fetch-model.sh
```

The download is about 2.7 GB. The script resumes partial downloads with `curl -C -` and verifies the SHA-256.

## Start

Foreground:

```bash
./llm/start-16k.sh
```

Background:

```bash
nohup ./llm/start-16k.sh > server16.log 2>&1 &
```

Then open <http://localhost:8080>. The server listens on `127.0.0.1` only.

Equivalent command:

```bash
llama-server \
  -m Qwen3.5-4B-Artemis-Q4_K_M.gguf \
  --no-mmproj -np 1 --port 8080 \
  -c 16384 -ctk q8_0 -ctv q8_0 -fa on \
  --jinja -ngl 99 --host 127.0.0.1 \
  --metrics --reasoning off
```

Flags that matter:

- `-c 16384`: context size. 16K is the best trade-off on 4 GB.
- `-ctk q8_0 -ctv q8_0`: quantized KV cache, roughly half the memory of f16.
- `-fa on`: Flash Attention. This llama.cpp build wants an explicit value. Bare `-fa` fails.
- `-ngl 99`: offload all layers to Vulkan.
- `--jinja`: use the chat template stored in the GGUF.
- `--reasoning off`: disable thinking for chat.
- `--no-mmproj`: never load the vision projector.

The model card suggests `"chat_template_kwargs": {"enable_thinking": false}` in API requests. `--reasoning off` is the server-side equivalent in this build and was used for all measurements. If you call `/v1/chat/completions` directly and still see reasoning tokens, add the request field as well.

## Measured results

Test method: one slot, greedy decoding (`temperature: 0`), 40 generated tokens, 10-token prompt, thinking off, all layers on the GPU, desktop session running. Generation speed is from llama.cpp's `timings.predicted_per_second`. GPU memory is `mem_info_vram_used` after the request.

| Context | KV | FA | Generation | Prompt | GPU memory | GTT |
|---|---|---|---|---|---|---|
| 8K | f16 | off | 29.40 tok/s | 47.11 tok/s | 4.01 GB | 146 MB |
| 8K | q8_0 | on | 32.39 tok/s | 62.87 tok/s | 3.62 GB | 146 MB |
| **16K** | **q8_0** | **on** | **33.26 tok/s** | 43.27 tok/s | **3.87 GB** | 150 MB |
| 32K | q4_0 | on | 32.44 tok/s | 38.67 tok/s | 4.07 GB | 171 MB |

Observations:

- `-fa on` plus `q8_0` KV is the real win. It is faster than f16 KV and uses less memory.
- 16K q8_0 is the fastest run and leaves about 130 MB of VRAM headroom in a desktop session.
- 32K q4_0 still fits, but 4.07 GB is effectively the whole card. A browser tab or a video can push it into GTT and slow everything down.
- 8K q8_0 is the safe choice if you need maximum free VRAM.
- Prompt numbers use a short 10-token prompt, so they are indicative, not a long-context benchmark.

Environment: Fedora 43, kernel 7.3.6, Mesa RADV 25.3.6, llama.cpp `a274a39`, Qwen3.5-4B-Artemis Q4_K_M.

## Benchmark it yourself

```bash
./llm/benchmark.sh 16384 q8_0
```

The script starts a temporary server on port 8081, waits for health, sends one completion, prints the timings and VRAM, then stops it. It refuses to start if another `llama-server` is already running, because two models will not fit in 4 GB.

Useful variants:

```bash
./llm/benchmark.sh 8192 q8_0
./llm/benchmark.sh 32768 q4_0
```

## Why not a larger model

A 4 GB card cannot hold a 30B-class model even at aggressive quantization. Qwen3.5-4B Q4_K_M is already 2.71 GB before the KV cache and compute buffers. A 7B Q4 model leaves too little room for a useful context, and a 14B or 30B model does not fit at all without offloading to system RAM, which drops generation speed to a few tokens per second.

The `Q5_K_S` file is 2.90 GB. It might fit at a short context, but 16K q8_0 would be very close to the 4 GB limit. It was not tested here.

## Stop and clean up

```bash
pkill -x llama-server
```

The model, build, and logs stay in `$LLM_BASE`. Remove that directory to reclaim about 4-5 GB.

## Model license

The model is Apache-2.0, per its Hugging Face card. This repository's MIT license does not cover the model weights. Downloading and using the model is subject to its own license.
