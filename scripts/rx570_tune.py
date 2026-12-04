#!/usr/bin/env python3
"""
RX 570 (Polaris 20 / GV-RX570GAMING-4GD-MI) runtime PowerPlay tuner.

Builds a modified 833-byte ATOM_Tonga_POWERPLAYTABLE (v7.1) from the card's
original table. No VBIOS flashing is involved: the kernel applies the table
through /sys/class/drm/card*/device/pp_table at runtime.

Verified fields (offsets from the table header):
  usPowerControlLimit        +31  (% over TDP, 50 = +50%)
  ulMaxODEngineClock         +23  (10 kHz)
  ulMaxODMemoryClock         +27  (10 kHz)
  usStateArrayOffset         +35
  usFanTableOffset           +37
  usMclkDependencyTableOffset+43
  usSclkDependencyTableOffset+45
  usPowerTuneTableOffset     +57
PowerTune (rev 4):
  usTDP +1, usTDC +5, usMaximumPowerDeliveryLimit +15,
  usTjMax +17, usSoftwareShutdownTemp +23, usBoostPowerLimit +43
"""
import argparse
import struct
import sys

FAN_TABLE_SIZE = 47  # ATOM_Polaris_Fan_Table, packed


def u16(b, o):
    return struct.unpack_from('<H', b, o)[0]


def u32(b, o):
    return struct.unpack_from('<I', b, o)[0]


def put16(b, o, v):
    struct.pack_into('<H', b, o, v & 0xFFFF)


def put32(b, o, v):
    struct.pack_into('<I', b, o, v & 0xFFFFFFFF)


def load(path):
    b = bytearray(open(path, 'rb').read())
    if len(b) != 833:
        raise SystemExit(f"{path}: expected 833 bytes, got {len(b)}")
    if u16(b, 0) != 833 or b[2:4] != b'\x07\x01':
        raise SystemExit(f"{path}: not a Tonga/Polaris PowerPlay v7.1 table")
    return b


def describe(b):
    po = u16(b, 57)
    fo = u16(b, 37)
    so = u16(b, 45)
    mo = u16(b, 43)
    print(f"power limit        : {u16(b, po + 15)} W (boost {u16(b, po + 43)} W)")
    print(f"TDP/TDC/Tjmax      : {u16(b, po + 1)} W / {u16(b, po + 5)} A / {u16(b, po + 17)} C")
    print(f"OD caps            : {u32(b, 23) // 100} MHz core / {u32(b, 27) // 100} MHz mem")
    print(f"SCLK max           : {u32(b, so + 2 + 7 * 15 + 3) // 100} MHz "
          f"(offset {struct.unpack_from('<h', b, so + 2 + 7 * 15 + 1)[0]:+d} mV)")
    print(f"MCLK max           : {u32(b, mo + 2 + 2 * 13 + 7) // 100} MHz")
    print(f"fan                : {u16(b, fo + 8)/100:.0f}/{u16(b, fo + 10)/100:.0f}/{u16(b, fo + 12)/100:.0f}% at "
          f"{u16(b, fo + 2)/100:.0f}/{u16(b, fo + 4)/100:.0f}/{u16(b, fo + 6)/100:.0f} C, "
          f"Tmax {u16(b, fo + 14)/100:.0f} C, target {b[fo + 27]} C")


def tune(b, sclk, mclk, power, fan_profile, vdd_offset=None):
    po = u16(b, 57)
    so = u16(b, 45)
    mo = u16(b, 43)
    fo = u16(b, 37)

    # Keep the table's own OD limits as the hard ceiling.
    od_sclk = u32(b, 23) // 100
    od_mclk = u32(b, 27) // 100
    if not (300 <= sclk <= od_sclk):
        raise SystemExit(f"core clock {sclk} outside 300..{od_sclk} MHz")
    if not (300 <= mclk <= od_mclk):
        raise SystemExit(f"mem clock {mclk} outside 300..{od_mclk} MHz")
    if not (60 <= power <= 180):
        raise SystemExit(f"power limit {power} W outside 60..180 W")

    # PowerTune: the SMU package power limit is usMaximumPowerDeliveryLimit.
    put16(b, po + 15, power)
    put16(b, po + 43, max(power, u16(b, po + 43)))
    put16(b, po + 17, 90)         # Tjmax, do not raise
    put16(b, po + 23, 94)         # software shutdown, do not raise

    # Last SCLK / MCLK DPM level.
    put32(b, so + 2 + 7 * 15 + 3, sclk * 100)
    put32(b, mo + 2 + 2 * 13 + 7, mclk * 100)
    if vdd_offset is not None:
        if not (-150 <= vdd_offset <= 100):
            raise SystemExit("vdd offset outside -150..+100 mV")
        put16(b, so + 2 + 7 * 15 + 1, vdd_offset)

    if fan_profile == 'aggressive':
        put16(b, fo + 2, 4000)    # Tmin 40 C
        put16(b, fo + 4, 6000)    # Tmed 60 C
        put16(b, fo + 6, 7500)    # Thigh 75 C
        put16(b, fo + 8, 2500)    # 25%
        put16(b, fo + 10, 4500)   # 45%
        put16(b, fo + 12, 7000)   # 70%
        put16(b, fo + 14, 9000)   # Tmax 90 C
        put16(b, fo + 17, 100)    # max PWM %
        b[fo + 27] = 68           # advanced controller target
        b[fo + 28] = 30           # minimum PWM %
    elif fan_profile == 'quiet':
        pass                      # leave VBIOS curve
    else:
        raise SystemExit(f"unknown fan profile {fan_profile}")


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--source', default='pp_table_orig.bin')
    p.add_argument('--out')
    p.add_argument('--sclk', type=int)
    p.add_argument('--mclk', type=int)
    p.add_argument('--power', type=int)
    p.add_argument('--vdd-offset', type=int, default=None,
                   help='experimental usVddcOffset; no effect on SVID2 voltage on this card')
    p.add_argument('--fan', choices=['quiet', 'aggressive'], default='quiet')
    p.add_argument('--describe', action='store_true')
    a = p.parse_args()

    b = load(a.source)
    if a.describe or a.out is None and a.sclk is None:
        describe(b)
        if a.out is None:
            return
    if a.sclk is not None:
        tune(b, a.sclk, a.mclk, a.power, a.fan, a.vdd_offset)
    if a.out:
        open(a.out, 'wb').write(b)
        print(f"wrote {a.out}")
        describe(b)


if __name__ == '__main__':
    main()
