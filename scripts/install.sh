#!/usr/bin/env bash
# Install runtime RX 570 tuning: PowerPlay table, OverDrive service, idle governor.
# Usage:
#   sudo ./scripts/install.sh            # install, do not enable
#   sudo ./scripts/install.sh --enable   # install and start now
#   ./scripts/install.sh --dry-run       # show actions without writing
set -euo pipefail

REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
STATE=/var/lib/rx570
CONFIG=/etc/default/rx570-tune
ENABLE=0
DRY=0

for arg in "$@"; do
    case "$arg" in
        --enable) ENABLE=1 ;;
        --dry-run) DRY=1 ;;
        -h|--help)
            sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "unknown option: $arg" >&2
            exit 2
            ;;
    esac
done

if [ "$DRY" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
    echo "run as root: sudo $0 $*" >&2
    exit 1
fi

command -v python3 >/dev/null 2>&1 || {
    echo "python3 is required" >&2
    exit 1
}

DEV=""
for d in /sys/class/drm/card*/device; do
    [ -e "$d/pp_table" ] || continue
    [ "$(cat "$d/vendor" 2>/dev/null || true)" = "0x1002" ] || continue
    [ "$(cat "$d/device" 2>/dev/null || true)" = "0x67df" ] || continue
    DEV="$d"
    break
done

if [ -z "$DEV" ]; then
    echo "RX 570 (1002:67df) not found" >&2
    exit 1
fi

if [ -r "$CONFIG" ]; then
    # shellcheck disable=SC1090
    . "$CONFIG"
fi
: "${RX570_SCLK:=1475}"
: "${RX570_SCLK_MV:=1150}"
: "${RX570_MCLK:=1950}"
: "${RX570_MCLK_MV:=1000}"
: "${RX570_IDLE_MCLK:=1000}"
: "${RX570_IDLE_MCLK_MV:=950}"

echo "GPU:     $DEV"
echo "Profile: ${RX570_SCLK} MHz @ ${RX570_SCLK_MV} mV, ${RX570_MCLK} MHz @ ${RX570_MCLK_MV} mV"
echo "Idle:    ${RX570_IDLE_MCLK} MHz @ ${RX570_IDLE_MCLK_MV} mV"

if [ "$DRY" -eq 1 ]; then
    echo "would save original table to $STATE/pp_table_orig.bin"
    echo "would generate $STATE/pp_table_tuned.bin"
    echo "would install scripts to /usr/local/sbin and $CONFIG"
    echo "would install systemd units and the resume hook"
    [ "$ENABLE" -eq 1 ] && echo "would enable and start the services"
    exit 0
fi

install -d -m 755 "$STATE" /usr/local/sbin /etc/systemd/system-sleep
install -d -m 755 "$(dirname "$CONFIG")"

if [ -s "$STATE/pp_table_orig.bin" ]; then
    echo "keeping existing $STATE/pp_table_orig.bin"
else
    cat "$DEV/pp_table" >"$STATE/pp_table_orig.bin"
    echo "saved original PowerPlay table"
fi

if [ "$(stat -c%s "$STATE/pp_table_orig.bin")" -ne 833 ]; then
    echo "backup is not an 833-byte PowerPlay table; aborting" >&2
    exit 1
fi

python3 "$REPO/scripts/rx570_tune.py" \
    --source "$STATE/pp_table_orig.bin" \
    --sclk "$RX570_SCLK" --mclk "$RX570_MCLK" --power 140 --fan aggressive \
    --out "$STATE/pp_table_tuned.bin"

install -m 755 "$REPO/scripts/rx570-tune" /usr/local/sbin/rx570-tune
install -m 755 "$REPO/scripts/rx570-mclk-governor" /usr/local/sbin/rx570-mclk-governor
install -m 755 "$REPO/scripts/rx570-sleep" /etc/systemd/system-sleep/rx570-tune
install -m 644 "$REPO/systemd/rx570-tune.service" /etc/systemd/system/rx570-tune.service
install -m 644 "$REPO/systemd/rx570-mclk-governor.service" /etc/systemd/system/rx570-mclk-governor.service

if [ -e "$CONFIG" ]; then
    echo "keeping existing $CONFIG"
else
    cat >"$CONFIG" <<EOF
# RX 570 runtime profile. Read by rx570-tune and rx570-mclk-governor.
RX570_SCLK=$RX570_SCLK
RX570_SCLK_MV=$RX570_SCLK_MV
RX570_MCLK=$RX570_MCLK
RX570_MCLK_MV=$RX570_MCLK_MV
RX570_IDLE_MCLK=$RX570_IDLE_MCLK
RX570_IDLE_MCLK_MV=$RX570_IDLE_MCLK_MV
EOF
    chmod 644 "$CONFIG"
    echo "wrote $CONFIG"
fi

systemctl daemon-reload

if [ "$ENABLE" -eq 1 ]; then
    systemctl enable --now rx570-tune.service rx570-mclk-governor.service
    echo "services enabled and started"
else
    echo "services installed but not enabled"
    echo "enable with: sudo systemctl enable --now rx570-tune.service rx570-mclk-governor.service"
fi

if ! grep -q 'amdgpu.ppfeaturemask' /proc/cmdline; then
    echo
    echo "Kernel parameter missing. OverDrive voltage control needs:"
    echo "  sudo grubby --update-kernel=ALL --args=\"amdgpu.ppfeaturemask=0xfff7ffff amdgpu.rebar=1\""
    echo "  sudo reboot"
fi

echo
echo "Check: systemctl status rx570-tune rx570-mclk-governor"
echo "Logs:  /var/log/rx570-tune.log /var/log/rx570-mclk-governor.log"
