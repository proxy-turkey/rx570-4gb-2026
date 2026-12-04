#!/usr/bin/env bash
# Software fallback media test for the RX 570:
# HDR10 tone mapping, 4:2:2 10-bit decode, AV1 decode. GPU presentation uses
# mpv gpu-next/libplacebo shaders; 4:2:2 and AV1 decode fall back to the CPU.
set -euo pipefail

DIR=$(mktemp -d /tmp/rx570-media.XXXXXX)
trap 'rm -rf "$DIR"' EXIT
cd "$DIR"

for cmd in ffmpeg mpv; do
    command -v "$cmd" >/dev/null 2>&1 || {
        echo "$cmd is required" >&2
        exit 1
    }
done

echo "== generating HDR10 10-bit 4:2:0 sample =="
ffmpeg -hide_banner -loglevel error -y -f lavfi -i testsrc2=size=1920x1080:rate=30 -t 2 \
  -c:v libx265 -pix_fmt yuv420p10le \
  -color_primaries bt2020 -color_trc smpte2084 -colorspace bt2020nc \
  -x265-params "hdr10=1:master-display=G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)L(10000000,1):max-cll=1000,400" \
  hdr10.mkv

echo "== generating 4:2:2 10-bit sample =="
ffmpeg -hide_banner -loglevel error -y -f lavfi -i testsrc2=size=1920x1080:rate=30 -t 2 \
  -c:v libx265 -pix_fmt yuv422p10le 422.mkv

echo "== generating AV1 sample (CPU encoder) =="
ffmpeg -hide_banner -loglevel error -y -f lavfi -i testsrc2=size=1920x1080:rate=30 -t 2 \
  -c:v libsvtav1 -preset 8 -crf 35 av1.mkv

for f in hdr10 422 av1; do
    echo "== mpv software decode: $f =="
    mpv --no-config --no-audio --vo=null --frames=10 --hwdec=no \
        --tone-mapping=bt.2390 --hdr-compute-peak=yes --target-colorspace-hint=yes \
        "$f.mkv" 2>&1 | tail -5
done

echo "GPU tone mapping config: configs/mpv.conf (run mpv on the desktop)"
