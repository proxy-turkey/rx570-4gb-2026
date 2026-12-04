#!/usr/bin/env bash
# Start a temporary llama-server, run one greedy completion, and print timings.
# Usage: ./benchmark.sh [context] [kv-type]   e.g. 16384 q8_0
# Requires the model and llama-server in $LLM_BASE.
set -euo pipefail

LLM_BASE="${LLM_BASE:-$HOME/.local/share/rx570-llm}"
MODEL="${MODEL:-$LLM_BASE/Qwen3.5-4B-Artemis-Q4_K_M.gguf}"
BIN="${LLAMA_SERVER:-$LLM_BASE/llama.cpp/build/bin/llama-server}"
CTX="${1:-16384}"
KV="${2:-q8_0}"
PORT="${PORT:-8081}"
TMP=$(mktemp -d /tmp/rx570-bench.XXXXXX)
PID=""

cleanup() {
    if [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then
        kill "$PID" 2>/dev/null || true
        wait "$PID" 2>/dev/null || true
    fi
    rm -rf "$TMP"
}
trap cleanup EXIT

[ -x "$BIN" ] || { echo "missing $BIN; run build-llama-vulkan.sh" >&2; exit 1; }
[ -s "$MODEL" ] || { echo "missing $MODEL; run fetch-model.sh" >&2; exit 1; }

if pgrep -x llama-server >/dev/null 2>&1; then
    echo "another llama-server is running; stop it first to free VRAM" >&2
    echo "  pkill -x llama-server" >&2
    exit 1
fi

DEV=""
for d in /sys/class/drm/card*/device; do
    [ -e "$d/mem_info_vram_used" ] || continue
    [ "$(cat "$d/vendor" 2>/dev/null)" = "0x1002" ] || continue
    [ "$(cat "$d/device" 2>/dev/null)" = "0x67df" ] || continue
    DEV="$d"
    break
done

vram() {
    [ -n "$DEV" ] && cat "$DEV/mem_info_vram_used" || echo 0
}
gtt() {
    [ -n "$DEV" ] && cat "$DEV/mem_info_gtt_used" || echo 0
}

echo "context=$CTX kv=$KV port=$PORT"
"$BIN" -m "$MODEL" --no-mmproj -np 1 --port "$PORT" \
    -c "$CTX" -ctk "$KV" -ctv "$KV" -fa on \
    --jinja -ngl 99 --host 127.0.0.1 \
    --metrics --reasoning off >"$TMP/server.log" 2>&1 &
PID=$!

ready=0
for _ in $(seq 1 120); do
    if curl -sf --max-time 2 "http://127.0.0.1:$PORT/health" >/dev/null 2>&1; then
        ready=1
        break
    fi
    if ! kill -0 "$PID" 2>/dev/null; then
        echo "server exited during startup" >&2
        tail -20 "$TMP/server.log" >&2
        exit 1
    fi
    sleep 1
done
[ "$ready" -eq 1 ] || { echo "server did not become ready" >&2; tail -20 "$TMP/server.log" >&2; exit 1; }

echo "vram_before=$(vram) gtt_before=$(gtt)"
curl -sf --max-time 300 "http://127.0.0.1:$PORT/completion" \
    -H 'Content-Type: application/json' \
    -d '{"prompt":"Kendini tek cumleyle tanit.","n_predict":64,"temperature":0,"stream":false}' \
    -o "$TMP/completion.json"
echo "vram_after=$(vram) gtt_after=$(gtt)"

python3 - "$TMP/completion.json" <<'PY'
import json
import sys

r = json.load(open(sys.argv[1]))
t = r.get("timings", {})
print("content:", repr(r.get("content", "")[:160]))
for key in ("prompt_n", "prompt_per_second", "predicted_n", "predicted_per_second"):
    print(f"{key}: {t.get(key)}")
PY
