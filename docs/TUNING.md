# Runtime tuning

This page covers the GPU side: PowerPlay table, OverDrive voltages, ReBAR, and the idle MCLK governor. Everything is applied through sysfs at runtime. The VBIOS is untouched.

## Why the stock card is capped at 90 W

The card is a mining-oriented `GV-RX570GAMING-4GD-MI`. Its VBIOS advertises a 120 W TDP and a 150 W boost limit, but the PowerTune field `usMaximumPowerDeliveryLimit` is **90 W**. The amdgpu driver sends that value to the SMU as `PPSMC_MSG_PkgPwrSetLimit`, so `power1_cap` stays at 90 W no matter what the other fields say.

The runtime fix is to edit the 833-byte PowerPlay table (`pp_table`) that the driver exposes, then write it back. No flash is involved.

| Field | Offset | Meaning |
|---|---|---|
| `usPowerControlLimit` | +31 | Allowed percentage over TDP |
| `ulMaxODEngineClock` | +23 | OverDrive core ceiling, 10 kHz units |
| `ulMaxODMemoryClock` | +27 | OverDrive memory ceiling, 10 kHz units |
| `usStateArrayOffset` | +35 | DPM state array |
| `usFanTableOffset` | +37 | Fan curve |
| `usMclkDependencyTableOffset` | +43 | Memory DPM table |
| `usSclkDependencyTableOffset` | +45 | Core DPM table |
| `usPowerTuneTableOffset` | +57 | PowerTune record |
| `usMaximumPowerDeliveryLimit` | PowerTune +15 | Real package power cap |
| `usTjMax` | PowerTune +17 | Thermal limit, kept at 90 C |
| `usSoftwareShutdownTemp` | PowerTune +23 | Kept at 94 C |

`scripts/rx570_tune.py` validates the table size and revision, then writes only the last SCLK/MCLK DPM level, the power cap, the fan curve, and optionally a VDD offset. It never raises the thermal limits.

## Profiles

| | Stock | Max | Efficiency |
|---|---|---|---|
| Core | 1244 MHz | **1475 MHz @ 1150 mV** | 1450 MHz @ 1100 mV |
| Memory | 1750 MHz | **1950 MHz @ 1000 mV** | 1900 MHz @ 950 mV |
| Power limit | 90 W | **140 W** | 140 W |
| Fan curve | stock | 25/45/70% at 40/60/75 C | same |
| 5-minute 1440p | reference | **110-112 W, 68 C, fan 1760** | 99 W, 68 C, fan 1460 |

The voltage values are applied through `pp_od_clk_voltage`, not through the table. The table's `usVddcOffset` field did not change SVID2 voltage on this card. Use OverDrive for real voltage control.

### Test log

| Core / memory | Voltage | Result |
|---|---|---|
| 1450 / 1850 | 1150 / 900 mV | 5 min clean (earlier profile) |
| 1450 / 1850 | 1100 / 900 mV | 60 s clean, 94 W |
| 1450 / 1850 | 1075 / 900 mV | ring timeout after about 20 s |
| 1500 / 1850 | 1150 / 900 mV | ring timeout after about 10 s |
| 1450 / 1900 | 1100 / 950 mV | 5 min clean, 99 W |
| 1450 / 2000 | 1100 / 1000 mV | ring timeout after about 2.5 min |
| 1500 / 1900 | 1150 / 900 mV | GPU hang under 4K load, manual power cycle |
| **1475 / 1950** | **1150 / 1000 mV** | **5 min clean, 110-112 W, 68 C** |

Conclusions for this sample:

- 1500 MHz core is not stable even at 1150 mV.
- 1075 mV is below the stable voltage for 1450 MHz.
- 2000 MHz memory is not stable even at 1000 mV.
- 1475/1950 is the highest verified pair. Do not copy it to another card without testing.

## Applying it

The installer handles the normal path:

```bash
sudo ./scripts/install.sh --enable
```

Manual path:

```bash
# 1. Save the card's own table.
sudo install -d -m 755 /var/lib/rx570
sudo cat /sys/class/drm/card1/device/pp_table | sudo tee /var/lib/rx570/pp_table_orig.bin >/dev/null

# 2. Generate the tuned table.
sudo python3 scripts/rx570_tune.py \
  --source /var/lib/rx570/pp_table_orig.bin \
  --sclk 1475 --mclk 1950 --power 140 --fan aggressive \
  --out /var/lib/rx570/pp_table_tuned.bin

# 3. Install scripts and units.
sudo install -m 755 scripts/rx570-tune scripts/rx570-mclk-governor /usr/local/sbin/
sudo install -m 755 scripts/rx570-sleep /etc/systemd/system-sleep/rx570-tune
sudo install -m 644 systemd/rx570-tune.service systemd/rx570-mclk-governor.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now rx570-tune.service rx570-mclk-governor.service
```

`/etc/default/rx570-tune` controls both services:

```bash
RX570_SCLK=1475
RX570_SCLK_MV=1150
RX570_MCLK=1950
RX570_MCLK_MV=1000
RX570_IDLE_MCLK=1000
RX570_IDLE_MCLK_MV=950
```

If you change the clocks, regenerate the table with the same values. The service applies OverDrive point 7 for core and point 2 for memory. Confirm those indexes on your card first:

```bash
cat /sys/class/drm/card*/device/pp_od_clk_voltage
```

## ReBAR

The card exposes a 256 MB BAR by default. With **Above 4G Decoding** enabled in the firmware and `amdgpu.rebar=1` on the kernel command line, BAR0 becomes 4 GB:

```text
Region 0: Memory at ... (64-bit, prefetchable) [size=4G]
amdgpu: Detected VRAM RAM=4096M, BAR=4096M
```

Check:

```bash
sudo lspci -vv -s 0a:00.0 | grep -A2 'Region 0'
cat /sys/class/drm/card1/device/mem_info_vis_vram_total
```

Expected: `4294967296`.

On a 4 GB card the gaming gain from ReBAR is usually small and title-dependent. The LLM path also works without it, but the full BAR makes the 4 GB budget easier to manage.

## Idle MCLK governor

With two monitors connected (DP 1080p144 + HDMI 1080p), the amdgpu display policy kept MCLK at its maximum even when the GPU was idle. The governor watches `gpu_busy_percent` and `mem_busy_percent`:

- 10 seconds below 50% GPU and 60% memory: lower the OD MCLK ceiling to 1000 MHz at 950 mV. The effective DPM state drops to 300 MHz and board power to about 10 W.
- Any load above those thresholds: restore the 1950 MHz / 1000 mV ceiling within one second.
- The ceiling is re-read after resume, so a suspend cycle does not leave a stale value.

Service: `rx570-mclk-governor.service`. Log: `/var/log/rx570-mclk-governor.log`.

This is a workaround for the display policy, not a replacement for the DPM governor. It only changes the OverDrive memory ceiling.

## Boot and resume

- `rx570-tune.service` applies the table and OverDrive voltages at boot.
- `/etc/systemd/system-sleep/rx570-tune` calls the same script after resume.
- `rx570-mclk-governor.service` starts after the tune service and keeps the idle ceiling low.

Verify:

```bash
systemctl status rx570-tune rx570-mclk-governor
tail -20 /var/log/rx570-tune.log
tail -20 /var/log/rx570-mclk-governor.log
```

## Rollback

Current boot:

```bash
sudo systemctl disable --now rx570-tune.service rx570-mclk-governor.service
sudo rm -f /etc/systemd/system-sleep/rx570-tune
sudo sh -c 'cat /var/lib/rx570/pp_table_orig.bin > /sys/class/drm/card1/device/pp_table'
```

The OverDrive interface can also be reset directly:

```bash
OD=/sys/class/drm/card1/device/pp_od_clk_voltage
echo r | sudo tee "$OD"
echo c | sudo tee "$OD"
```

Full stock, including kernel parameters:

```bash
sudo grubby --update-kernel=ALL --remove-args="amdgpu.ppfeaturemask"
sudo grubby --update-kernel=ALL --remove-args="amdgpu.rebar=1"
sudo reboot
```

No VBIOS write means a reboot is always a recovery path. If the card hangs under load, hold the power button; the next boot applies the tuned service again, so disable the service first if you want to boot stock.

## What was not done

- No VBIOS or memory timing flash. This card has no BIOS switch and no CH341A recovery path was available.
- No CU unlock. The card reports 32 active CUs; the other four are probably fused off.
- No 4K overclock validation. The 5-minute test used 1440p.
- No VRM temperature reading. The card does not expose it through hwmon.
