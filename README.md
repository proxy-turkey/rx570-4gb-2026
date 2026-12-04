# RX 570 4 GB in 2026

Runtime power tuning, ReBAR, idle power control, and a 4B LLM at **33 tok/s** on a 2017 Polaris card.

This repository documents one complete, measured build on a **Gigabyte GV-RX570GAMING-4GD-MI** running Fedora 43. Every GPU change is applied at runtime through sysfs. **No VBIOS was flashed**, so a reboot always returns the card to stock.

The result is a card that idles at about **10 W**, sustains **110-112 W** under load instead of the stock 90 W cap, exposes its full **4 GB BAR**, and runs `turintech/Qwen3.5-4B-Artemis-GGUF` with a **16K context** at **33.26 tok/s** generation on Vulkan.

> Tested on exactly one card. Polaris silicon varies. Read [docs/SAFETY.md](docs/SAFETY.md) before applying the overclock.

## Test system

| Component | Detail |
|---|---|
| GPU | Gigabyte GV-RX570GAMING-4GD-MI, Polaris 20, 2048 SP, 4 GB Hynix GDDR5, 256-bit |
| PCI ID | `1002:67df`, subsystem `1458:2304` |
| OS | Fedora Linux 43, kernel `7.3.6-100.fc43.x86_64` |
| Graphics | Mesa RADV 25.3.6, Vulkan 1.4 |
| LLM runtime | llama.cpp `a274a39`, Vulkan backend |
| Model | Qwen3.5-4B-Artemis Q4_K_M, 2,714,078,432 bytes |

## Measured results

### GPU profiles

| Profile | Core | Memory | Power limit | 5-minute load |
|---|---|---|---|---|
| Stock | 1244 MHz | 1750 MHz | 90 W | reference |
| **Max (used here)** | **1475 MHz @ 1150 mV** | **1950 MHz @ 1000 mV** | **140 W** | **110-112 W, 68 C, 0 errors** |
| Efficiency | 1450 MHz @ 1100 mV | 1900 MHz @ 950 mV | 140 W | 99 W, 68 C |

- 1500 MHz core and 2000 MHz memory were unstable on this sample (ring timeout). 1475/1950 is the verified ceiling.
- The card reports 140 W as its power cap, but actual board power during the test was 110-112 W.
- The 1440p load test ran for 5 minutes. VRM temperature is not exposed by this card, so 4K plus overclock was not validated.
- ReBAR is enabled: BAR0 is **4 GB**, `mem_info_vis_vram_total` is **4294967296**.
- The idle governor lowers the memory ceiling after 10 seconds of inactivity. Effective MCLK drops to **300 MHz** and board power to about **10 W**.

### LLM benchmarks

All runs used Qwen3.5-4B-Artemis Q4_K_M, one slot, greedy decoding, 40 generated tokens, thinking off, and `-ngl 99` on the Vulkan backend. GPU memory is total observed VRAM, including the desktop compositor.

| Context | KV cache | Flash attention | Generation | Prompt | GPU memory |
|---|---|---|---|---|---|
| 8K | f16 | off | 29.40 tok/s | 47.11 tok/s | 4.01 GB |
| 8K | q8_0 | `-fa on` | 32.39 tok/s | **62.87 tok/s** | **3.62 GB** |
| **16K** | **q8_0** | **`-fa on`** | **33.26 tok/s** | 43.27 tok/s | **3.87 GB** |
| 32K | q4_0 | `-fa on` | 32.44 tok/s | 38.67 tok/s | 4.07 GB |

- **16K + q8_0 + `-fa on` is the sweet spot**: fastest generation, comfortable headroom, useful context.
- 8K + q8_0 is the low-memory option at 3.62 GB.
- 32K + q4_0 fits, but 4.07 GB leaves almost no room for the desktop. Use it only for headless work.
- The model card reports 3.5 GiB peak at 8K on an NVIDIA card. Our totals are higher because they include the Linux desktop and browser.

## What is in this repository

```text
scripts/     PowerPlay table generator, tune service, idle MCLK governor, installer
systemd/     Boot and resume integration
llm/         Vulkan build, model fetch, 16K launcher, benchmark, OpenCL and media tests
configs/     mpv HDR/tone-mapping and vkBasalt FSR 1 configuration
docs/        Tuning notes, LLM details, fallbacks, safety, Turkish archive
```

The VBIOS dump, `pp_table` binaries, and the GGUF model are intentionally **not** included. The table is generated from the card's own `/sys/class/drm/card*/device/pp_table`, so it matches the hardware instead of shipping someone else's binary.

## Quick start

### 1. Runtime GPU tuning

Requirements: an RX 570 (`1002:67df`), Python 3, systemd, and a kernel with the amdgpu OverDrive interface. Fedora commands:

```bash
sudo dnf install python3
git clone https://github.com/proxy-turkey/rx570-4gb-2026.git
cd rx570-4gb-2026
sudo ./scripts/install.sh --enable
```

The installer:

- detects the RX 570,
- backs up the original PowerPlay table to `/var/lib/rx570/pp_table_orig.bin`,
- generates the 1475/1950/140 W table from that backup,
- installs the scripts, services, and resume hook,
- writes `/etc/default/rx570-tune` with the profile values.

It does not change kernel parameters. For OverDrive voltage control and ReBAR, add:

```bash
sudo grubby --update-kernel=ALL --args="amdgpu.ppfeaturemask=0xfff7ffff amdgpu.rebar=1"
sudo reboot
```

ReBAR also needs **Above 4G Decoding** enabled in the motherboard firmware. On this board there was no separate "Re-Size BAR Support" switch, and none was needed.

Check the result:

```bash
systemctl status rx570-tune rx570-mclk-governor
cat /sys/class/drm/card1/device/pp_od_clk_voltage
cat /sys/class/drm/card1/device/pp_dpm_mclk
cat /sys/class/drm/card1/device/hwmon/hwmon*/power1_input
```

Expected: core point 7 at 1475 MHz / 1150 mV, idle MCLK 300 MHz, load MCLK 1950 MHz, power cap 140 W.

### 2. The 16K LLM server

Fedora build dependencies:

```bash
sudo dnf install cmake gcc-c++ git glslc glslang vulkan-loader-devel spirv-tools spirv-headers-devel
```

Build and fetch:

```bash
./llm/build-llama-vulkan.sh
./llm/fetch-model.sh
```

Start the server:

```bash
./llm/start-16k.sh
```

Open **http://localhost:8080**. The server binds to `127.0.0.1` only. Stop it with `Ctrl-C` or `pkill -x llama-server`.

To run it in the background:

```bash
nohup ./llm/start-16k.sh > server16.log 2>&1 &
```

The exact command is:

```bash
llama-server \
  -m Qwen3.5-4B-Artemis-Q4_K_M.gguf \
  --no-mmproj -np 1 --port 8080 \
  -c 16384 -ctk q8_0 -ctv q8_0 -fa on \
  --jinja -ngl 99 --host 127.0.0.1 \
  --metrics --reasoning off
```

`-fa on` is the syntax this llama.cpp build expects. Bare `-fa` fails with `unknown value for --flash-attn`.

## Documentation

- [docs/TUNING.md](docs/TUNING.md): PowerPlay offsets, OverDrive values, ReBAR, governor, test matrix, rollback.
- [docs/LLM.md](docs/LLM.md): model details, Vulkan build, KV-cache results, benchmark method.
- [docs/FALLBACKS.md](docs/FALLBACKS.md): what software can and cannot replace on this hardware.
- [docs/SAFETY.md](docs/SAFETY.md): power, thermal, and recovery limits.
- [docs/tr](docs/tr): original Turkish research notes.

## Rollback

Immediate stock for the current boot:

```bash
sudo systemctl disable --now rx570-tune.service rx570-mclk-governor.service
sudo rm -f /etc/systemd/system-sleep/rx570-tune
sudo sh -c 'cat /var/lib/rx570/pp_table_orig.bin > /sys/class/drm/card1/device/pp_table'
```

Full stock, including kernel parameters and ReBAR:

```bash
sudo grubby --update-kernel=ALL --remove-args="amdgpu.ppfeaturemask"
sudo grubby --update-kernel=ALL --remove-args="amdgpu.rebar=1"
sudo reboot
```

Because the VBIOS was never modified, removing power or rebooting always restores the stock card.

## Limits

- **No VBIOS flash.** Memory timing straps remain stock. Flashing needs a recovery path (dual BIOS or CH341A), which this card does not have.
- **32 active CUs.** Four CUs are disabled and likely fused. No software unlock was attempted.
- **No AV1 decode, HDMI 2.1, DP 2.1, DSC, PCIe 4/5, or DX12 Ultimate hardware.** These are silicon limits.
- **No official ROCm support for gfx803.** OpenCL works through Mesa Rusticl; compute and LLM work through Vulkan.
- **FSR 2/3 and frame generation are not native.** They require Proton-side tools such as OptiScaler or lsfg-vk. FSR 1 works through vkBasalt or gamescope.

## License

Repository code and documentation: MIT. The model is Apache-2.0 and is downloaded separately from Hugging Face. See [LICENSE](LICENSE) and the model card.
