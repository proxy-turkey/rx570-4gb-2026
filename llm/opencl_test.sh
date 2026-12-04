#!/usr/bin/env bash
# OpenCL check through Mesa Rusticl on gfx803.
set -u

command -v clinfo >/dev/null 2>&1 || {
    echo "clinfo is required: sudo dnf install clinfo" >&2
    exit 1
}

export RUSTICL_ENABLE=radeonsi
echo "== clinfo -l =="
clinfo -l 2>&1 || true
echo "== clinfo (first 120 lines) =="
clinfo 2>&1 | sed -n '1,120p'
