#!/usr/bin/env python3
"""Parse AMD Polaris/Tonga PowerPlay table (ATOM_Tonga_POWERPLAYTABLE v7.x)."""
import struct, sys

def u8(b,o): return b[o]
def u16(b,o): return struct.unpack_from('<H', b, o)[0]
def u32(b,o): return struct.unpack_from('<I', b, o)[0]

def main(path):
    b = open(path,'rb').read()
    print(f"file={path} size={len(b)}")
    print(f"hdr size={u16(b,0)} fmt_rev={u8(b,2)} content_rev={u8(b,3)} table_rev={u8(b,4)} hdr_size={u16(b,5)}")
    print(f"golden_ppid={u32(b,7)} golden_rev={u32(b,11)} format_id={u16(b,15)} voltage_time={u16(b,17)}")
    print(f"platform_caps=0x{u32(b,19):08x}")
    print(f"max_od_sclk={u32(b,23)} max_od_mclk={u32(b,27)}")
    print(f"power_control_limit={u16(b,31)} ulv_offset={u16(b,33)}")
    names = ["state","fan","thermal","reserv","mclk_dep","sclk_dep","vddc_lut","vddgfx_lut",
             "mm_dep","vce_state","ppm","powertune","hard_limit","pcie","gpio"]
    offs = {}
    o = 35
    for n in names:
        offs[n] = u16(b,o); o += 2
    print("offsets:", {k:hex(v) for k,v in offs.items()})
    print("reserved:", [hex(u16(b,o+2*i)) for i in range(6)])

    # fan table
    fo = offs['fan']
    if fo:
        f = b[fo:]
        print(f"\nFAN rev={f[0]} hyst={f[1]} Tmin={u16(f,2)/100}C Tmed={u16(f,4)/100}C Thigh={u16(f,6)/100}C "
              f"PWMmin={u16(f,8)/100}% PWMmed={u16(f,10)/100}% PWMhigh={u16(f,12)/100}% Tmax={u16(f,14)/100}C")
        print(f"    mode={f[16]} pwmmax={u16(f,17)/100}% sens={u16(f,19)} rpmmax={u16(f,21)} "
              f"acoustic_sclk={u32(f,23)} targetT={f[27]} minPWM={f[28]/100}%")
        if len(f) >= 29+14:
            print(f"    gains edge={u16(f,29)} hotspot={u16(f,31)} liquid={u16(f,33)} vr_vddc={u16(f,35)} "
                  f"vr_mvdd={u16(f,37)} plx={u16(f,39)} hbm={u16(f,41)}")
            print(f"    zeroRPM={f[43]} stopT={f[44]} startT={f[45]}")

    # sclk dependency
    so = offs['sclk_dep']
    n = b[so+1]
    print(f"\nSCLK_DEP rev={b[so]} entries={n}")
    for i in range(n):
        e = so+2+i*16
        print(f"  {i}: vdd_idx={b[e]} vdd_off={u16(b,e+1)} sclk={u32(b,e+3)} edc={u16(b,e+7)} "
              f"relT={b[e+9]} cks=0x{b[e+10]:02x} sclk_off={u32(b,e+11)}")

    # mclk dependency
    mo = offs['mclk_dep']
    n = b[mo+1]
    print(f"\nMCLK_DEP rev={b[mo]} entries={n}")
    for i in range(n):
        e = mo+2+i*13
        print(f"  {i}: vdd_idx={b[e]} vddci={u16(b,e+1)} vddgfx_off={u16(b,e+3)} mvdd={u16(b,e+5)} "
              f"mclk={u32(b,e+7)} res={u16(b,e+11)}")

    # voltage lookup
    vo = offs['vddc_lut']
    n = b[vo+1]
    print(f"\nVDDC_LUT rev={b[vo]} entries={n}")
    for i in range(n):
        e = vo+2+i*8
        print(f"  {i}: vdd={u16(b,e)} cacLow={u16(b,e+2)} cacMid={u16(b,e+4)} cacHigh={u16(b,e+6)}")

    # powertune
    po = offs['powertune']
    if po:
        p = b[po:]
        print(f"\nPOWERTUNE rev={p[0]} TDP={u16(p,1)} configTDP={u16(p,3)} TDC={u16(p,5)} "
              f"batt_limit={u16(p,7)} small_limit={u16(p,9)} lowCAC={u16(p,11)} highCAC={u16(p,13)} "
              f"max_power_delivery={u16(p,15)} Tjmax={u16(p,17)} dataset={u16(p,19)} EDC={u16(p,21)} "
              f"sw_shutdown={u16(p,23)} clock_stretch={u16(p,25)} hotspot_limit={u16(p,27)} "
              f"vr_vddc={u16(p,33)} vr_mvdd={u16(p,35)} boost_power_limit={u16(p,43)}")

    # hard limits
    ho = offs['hard_limit']
    if ho:
        n = b[ho+1]
        print(f"\nHARD_LIMIT rev={b[ho]} entries={n}")
        for i in range(n):
            e = ho+2+i*14
            print(f"  {i}: sclk={u32(b,e)} mclk={u32(b,e+4)} vddc={u16(b,e+8)} vddci={u16(b,e+10)} vddgfx={u16(b,e+12)}")

    # pcie
    xo = offs['pcie']
    if xo:
        n = b[xo+1]
        print(f"\nPCIE rev={b[xo]} entries={n}")
        for i in range(n):
            e = xo+2+i*8
            print(f"  {i}: gen={b[e]} lanes={b[e+1]} sclk={u32(b,e+4)}")

    # thermal controller
    to = offs['thermal']
    if to:
        print(f"\nTHERMAL rev={b[to]} type={b[to+1]} i2c={b[to+2]}/{b[to+3]} fanparams=0x{b[to+4]:02x} "
              f"minRPM={b[to+5]} maxRPM={b[to+6]} flags=0x{b[to+8]:02x}")

    # states
    so2 = offs['state']
    n = b[so2+1]
    print(f"\nSTATE rev={b[so2]} entries={n}")
    for i in range(n):
        e = so2+2+i*20
        print(f"  {i}: sclk_idx={b[e]}/{b[e+1]} mclk_idx={b[e+2]}/{b[e+3]} pcie={b[e+4]}/{b[e+5]} "
              f"lanes={b[e+6]}/{b[e+7]} class=0x{u16(b,e+8):04x} caps=0x{u32(b,e+10):08x} class2=0x{u16(b,e+14):04x}")

if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv)>1 else 'pp_table.bin')
