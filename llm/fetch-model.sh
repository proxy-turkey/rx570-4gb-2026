#!/usr/bin/env bash
# Download the tested Qwen3.5-4B-Artemis Q4_K_M file and verify its SHA-256.
set -euo pipefail

LLM_BASE="${LLM_BASE:-$HOME/.local/share/rx570-llm}"
MODEL="$LLM_BASE/Qwen3.5-4B-Artemis-Q4_K_M.gguf"
URL="https://huggingface.co/turintech/Qwen3.5-4B-Artemis-GGUF/resolve/main/Qwen3.5-4B-Artemis-Q4_K_M.gguf"
SHA256="9cc4043170052b9f99e56974ec0c5c63fbae36e562da031baea3658ad6348b05"

mkdir -p "$LLM_BASE"
command -v curl >/dev/null 2>&1 || {
    echo "curl is required" >&2
    exit 1
}

if [ -s "$MODEL" ]; then
    echo "checking existing $MODEL"
    if echo "$SHA256  $MODEL" | sha256sum -c -; then
        echo "model already downloaded and verified"
        exit 0
    fi
    echo "existing file failed verification; removing it" >&2
    rm -f "$MODEL"
fi

echo "downloading Qwen3.5-4B-Artemis Q4_K_M (2.71 GB)"
curl -L --fail --retry 3 --retry-delay 2 -C - -o "$MODEL" "$URL"

echo "$SHA256  $MODEL" | sha256sum -c -
echo "ready: $MODEL"
