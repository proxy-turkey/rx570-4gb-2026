# Hardware limits and software fallbacks

The RX 570 is a 2017 Polaris 20 card. Several features people associate with modern GPUs are simply not in the silicon. No driver, runtime, or shader pack can add them. This page separates what software can do from what it cannot.

## Fallback matrix

| Feature | Hardware | Software fallback | Status here |
|---|---|---|---|
| LLM compute | No ROCm gfx803 support | llama.cpp Vulkan, Mesa Rusticl | Verified |
| OpenCL | No official ROCm support | Mesa Rusticl (`RUSTICL_ENABLE=radeonsi`) | Verified, 32 CU, OpenCL 3.0 |
| AV1 decode | No | CPU `dav1d`; SVT-AV1 for encoding | Verified with 10-frame decode |
| HDR10 tone mapping | No dedicated tone-mapping block | mpv `gpu-next` + libplacebo shaders | Path verified headless |
| 4:2:2 10-bit decode | No | CPU decode, GPU presentation | Verified with 10-frame decode |
| FSR 1 | Not native | vkBasalt or gamescope | Installed, config included |
| FSR 2 / 3 | Not native | OptiScaler or Proton-side mods | Not tested, no Steam installed |
| Frame generation | Not native | lsfg-vk / Proton tools | Not tested |
| DX12 Ultimate mesh shaders, VRS, RT | No | VKD3D-Proton partial emulation | Not tested |
| HDMI 2.1, DP 2.1, DSC | No | None | Hardware limit |
| PCIe 4.0 / 5.0 | No, PCIe 3.0 | None | Hardware limit |
| ReBAR | Firmware + kernel | Above 4G Decoding + `amdgpu.rebar=1` | Verified, 4 GB BAR |
| CU unlock | 32 active of 36 | None attempted | VBIOS/fuse limit |

## LLM and compute

Official ROCm dropped `gfx803`. Two open paths remain:

1. **Vulkan compute** through llama.cpp. This is what runs Qwen3.5-4B at 33 tok/s. Mesa RADV exposes the card as a Vulkan 1.4 device.
2. **OpenCL 3.0** through Mesa Rusticl. `RUSTICL_ENABLE=radeonsi clinfo` reports 32 CUs at 1475 MHz. This is useful for small workloads but is not a drop-in ROCm replacement.

The `llm/opencl_test.sh` script prints the device summary. The `llm/build-llama-vulkan.sh` script builds the Vulkan backend.

## Media

The card has AMD's UVD/VCE blocks for H.264 and HEVC 4:2:0, but no AV1 decode engine and no 4:2:2 hardware decode. HDR tone mapping is done by the shader pipeline, not by a dedicated display block.

- `configs/mpv.conf` uses `vo=gpu-next`, Vulkan, BT.2390 tone mapping, and `hwdec=auto-safe`.
- `llm/test_media.sh` generates HDR10, 4:2:2 10-bit, and AV1 samples, then decodes 10 frames with `mpv --vo=null`.
- AV1 encoding uses `libsvtav1` on the CPU.
- The test ran headless. The desktop mpv window was not captured by the agent session; run `mpv` on the desktop to see the tone-mapped output.

## Games

- **FSR 1** works through vkBasalt (`configs/vkbasalt.conf`, launch with `ENABLE_VKBASALT=1 %command%`) or `gamescope -F fsr`.
- **FSR 2/3 and frame generation** are not native to this card. On Linux they depend on Proton-side tools such as OptiScaler or lsfg-vk. Results vary by title and are not validated here.
- **VKD3D-Proton** can translate DX12 calls, but mesh shaders, variable-rate shading, and ray tracing are hardware features. Some titles run; some do not.
- Steam was not installed on the test system, so game-level FSR and VKD3D tests were not run.

## Display and bus

- HDMI 2.1, DisplayPort 2.1, and DSC are not supported by Polaris 20. 4K at 60 Hz over HDMI 2.0 is possible with 4:2:0 chroma; high refresh 4K is not.
- The card is PCIe 3.0 x16. ReBAR helps with BAR size, not link speed.
- The card has 4 GB of GDDR5. Texture-heavy games at 1440p need reduced settings; 4K is not a realistic target for modern titles.

## What was deliberately not attempted

- **VBIOS flash for memory timings.** The card has no dual-BIOS switch and no CH341A programmer was available. A failed flash would brick the card.
- **CU unlock.** The four disabled CUs are likely fused. There is no reliable software unlock, and a VBIOS edit has the same recovery problem.
- **Voltage above 1150 mV or power above 140 W.** The VRM temperature is not readable, and the card is a mining variant with a modest cooler.
