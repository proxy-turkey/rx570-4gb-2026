#!/bin/bash
# Sample amdgpu clocks, power, temperature, and fan while a load runs.
# Usage: ./sample.sh [seconds]
set -u

D=""
for d in /sys/class/drm/card*/device; do
    [ -e "$d/pp_dpm_sclk" ] || continue
    [ "$(cat "$d/vendor" 2>/dev/null)" = "0x1002" ] || continue
    [ "$(cat "$d/device" 2>/dev/null)" = "0x67df" ] || continue
    D="$d"
    break
done

if [ -z "$D" ]; then
    echo "RX 570 not found" >&2
    exit 1
fi

H=$(ls -d "$D"/hwmon/hwmon* 2>/dev/null | head -1)
PCI=$(basename "$(readlink -f "$D")")
echo "device: $D ($PCI)"

for _ in $(seq 1 "${1:-30}"); do
    sclk=$(grep '\*' "$D/pp_dpm_sclk" 2>/dev/null | awk '{print $2}')
    mclk=$(grep '\*' "$D/pp_dpm_mclk" 2>/dev/null | awk '{print $2}')
    p=$(cat "$H/power1_input" 2>/dev/null || echo 0)
    t=$(cat "$H/temp1_input" 2>/dev/null || echo 0)
    f=$(cat "$H/fan1_input" 2>/dev/null || echo 0)
    u=$(cat "$D/gpu_busy_percent" 2>/dev/null || echo 0)
    echo "$(date +%H:%M:%S) sclk=${sclk:-?} mclk=${mclk:-?} pw=$((p/1000))mW temp=$((t/1000))C fan=$f gpu=$u%"
    sleep 1
done
