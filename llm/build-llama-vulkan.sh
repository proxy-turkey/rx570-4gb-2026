#!/usr/bin/env bash
# Build llama.cpp with the Vulkan backend for Polaris / gfx803.
# The build lives in $LLM_BASE (default: ~/.local/share/rx570-llm).
set -euo pipefail

LLM_BASE="${LLM_BASE:-$HOME/.local/share/rx570-llm}"
mkdir -p "$LLM_BASE"
cd "$LLM_BASE"

for cmd in git cmake; do
    command -v "$cmd" >/dev/null 2>&1 || {
        echo "$cmd is required" >&2
        exit 1
    }
done

if [ ! -d llama.cpp/.git ]; then
    git clone --depth 1 https://github.com/ggml-org/llama.cpp
fi

cmake -S llama.cpp -B llama.cpp/build \
    -DGGML_VULKAN=ON \
    -DCMAKE_BUILD_TYPE=Release

cmake --build llama.cpp/build -j"$(nproc)" --target llama-cli llama-server

echo
echo "Built:"
echo "  $LLM_BASE/llama.cpp/build/bin/llama-server"
echo "  $LLM_BASE/llama.cpp/build/bin/llama-cli"
echo "Next: ./llm/fetch-model.sh (from the repository root)"
