# Safety

This repository changes GPU clocks, voltages, fan behavior, and the power limit at runtime. It was validated on one card for five minutes. That is enough to expose an obvious instability, not enough to guarantee every game or workload.

**No VBIOS was flashed.** A reboot restores the stock firmware state, but the tuning service re-applies the profile at boot until it is disabled.

## Before you start

- Confirm the card is actually an RX 570 (`1002:67df`). The test card was mislabeled in an earlier note as an RX 550.
- Make sure the power supply and the PCIe connector can handle the card. The test card used a single 8-pin connector and drew 110-112 W board power.
- Check that the case has airflow. The fan curve is more aggressive than stock, but the cooler is a compact mining design.
- Do not raise `usTjMax` or `usSoftwareShutdownTemp`. The generator keeps them at 90 C and 94 C.
- Do not go above 140 W or 1150 mV on this profile.

## Silicon lottery

Polaris cards vary. A clock that is stable on this sample may crash on another card, and a card that is stable for five minutes may still fail in a long gaming session.

Use this sequence:

1. Start from the stock table.
2. Test one change at a time.
3. Run a real load for at least 5 minutes, then a longer session.
4. Back off 25-50 MHz if you see a driver reset, a black screen, corrupted output, or a ring timeout in `dmesg`.
5. Keep the original `pp_table` backup.

The tested ceiling on this sample was 1475 MHz core and 1950 MHz memory. 1500/2000 was unstable.

## Thermal limits

- The card reports edge temperature, not VRM temperature. A 68 C edge reading does not prove the VRM is cool.
- The fan curve reaches 70% at 75 C. If the fan is loud or the card throttles, lower the power limit before raising the fan further.
- The 5-minute test used a 1440p load. 4K plus overclock was not validated.

## Recovery

If the screen goes black or the driver hangs:

1. Wait 10 seconds. The amdgpu driver may recover with a ring timeout.
2. If it does not, hold the power button.
3. Boot with the services disabled if you need a guaranteed stock boot:
   ```bash
   sudo systemctl disable rx570-tune.service rx570-mclk-governor.service
   ```
4. Restore the original table:
   ```bash
   sudo sh -c 'cat /var/lib/rx570/pp_table_orig.bin > /sys/class/drm/card1/device/pp_table'
   ```

Because the VBIOS is untouched, a power cycle is always safe from a firmware perspective. The only persistent change is the systemd service and the files under `/var/lib/rx570`.

## Power and heat

The stock `power1_cap` is 90 W. The tuned table sets 140 W. Actual board power in the 5-minute test was 110-112 W, not 140 W. A synthetic load may draw closer to the cap.

Do not stack stress tests and games. Do not run FurMark-style loads for long periods on this cooler. If the card is in a small case, add airflow before applying the profile.

## Software risks

- `pp_table` writes are driver-specific. A kernel update can change the interface or reject the table. The service logs the failure and exits; it does not retry forever.
- The idle governor writes `pp_od_clk_voltage` every time it changes state. If the interface disappears after resume, it logs and keeps the last value.
- The LLM server binds to `127.0.0.1` only. Do not expose it to the internet without authentication and a reverse proxy.
- The model is downloaded from Hugging Face. Verify the SHA-256 if you care about supply-chain integrity.

## What this repository does not do

- It does not flash the VBIOS.
- It does not unlock disabled CUs.
- It does not add AV1 decode, HDMI 2.1, DP 2.1, DSC, PCIe 4/5, or DX12 Ultimate hardware features.
- It does not guarantee stability on your card.
