#!/usr/bin/env bash
# Start the tested 16K Qwen3.5-4B-Artemis configuration on Vulkan.
# Override with PORT, CTX, KV, MODEL, LLAMA_SERVER, or LLM_BASE.
set -euo pipefail

LLM_BASE="${LLM_BASE:-$HOME/.local/share/rx570-llm}"
MODEL="${MODEL:-$LLM_BASE/Qwen3.5-4B-Artemis-Q4_K_M.gguf}"
BIN="${LLAMA_SERVER:-$LLM_BASE/llama.cpp/build/bin/llama-server}"
PORT="${PORT:-8080}"
CTX="${CTX:-16384}"
KV="${KV:-q8_0}"

[ -x "$BIN" ] || {
    echo "llama-server not found at $BIN" >&2
    echo "run ./llm/build-llama-vulkan.sh first" >&2
    exit 1
}

[ -s "$MODEL" ] || {
    echo "model not found at $MODEL" >&2
    echo "run ./llm/fetch-model.sh first" >&2
    exit 1
}

exec "$BIN" \
    -m "$MODEL" \
    --no-mmproj -np 1 --port "$PORT" \
    -c "$CTX" -ctk "$KV" -ctv "$KV" -fa on \
    --jinja -ngl 99 --host 127.0.0.1 \
    --metrics --reasoning off "$@"
