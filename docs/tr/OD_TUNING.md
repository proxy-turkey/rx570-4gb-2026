# OverDrive / gerilim test günlüğü

> Arşiv notu: Bu, ilk çalışmanın Türkçe test günlüğüdür. Güncel profil ve kurulum için [TUNING.md](../TUNING.md) dosyasına bakın.

## Kurulum
- Kernel parametresi: `amdgpu.ppfeaturemask=0xfff7ffff` (PP_OVERDRIVE açık).
- `pp_od_clk_voltage` arayüzü aktif.
- Servis: `rx570-tune.service`, `pp_table` + OD gerilimlerini uygular.
- Max final: 1475 MHz @ 1150 mV, 1950 MHz @ 1000 mV, 140 W, agresif fan.
- Efficiency: 1450 MHz @ 1100 mV, 1900 MHz @ 950 mV, 140 W, agresif fan.

## Test matrisi

| Test | Sonuç | Güç / sıcaklık |
|---|---|---|
| 1450 @ 1150 / 1850 @ 900 | 5 dk temiz (eski final) | 105 W, 66-68 °C |
| 1450 @ 1100 / 1850 @ 900 | 60 sn temiz | 94 W, 61 °C |
| 1450 @ 1075 | ~20 sn, ring timeout | soft reset |
| 1500 @ 1150 / 1850 @ 900 | ~10 sn, ring timeout | soft reset |
| 1450 / 1900 @ 1100 / 950 | 5 dk temiz (efficiency) | 99 W, 66-68 °C |
| 1450 / 2000 @ 1100 / 1000 | ~2.5 dk, ring timeout | soft reset |
| 1500 / 1900 @ 1150 / 900 | 4K yükte GPU hang | manuel güç döngüsü |
| **1475 / 1950 @ 1150 / 1000** | **5 dk temiz (max final)** | **110-112 W, 68 °C, fan 1760** |

## Neden bu değerler?
- Çekirdek 1500 MHz, 1150 mV'ta bile 10 sn dayanmadı; 1450 MHz @ 1100 mV kararlı.
- 1075 mV, 1450 MHz'te ~20 sn dayandı; 1100 mV minimum kararlı voltaj.
- Bellek 1900 MHz @ 950 mV 5 dk temiz; 2000 MHz @ 1000 mV 2.5 dk sonra çöktü.
- 2000 MHz'in erken çökmesi ilk testte 1500 çekirdeğe bağlanmıştı; 1450'te de 2.5 dk dayandı, yani bellek de sınırda.
- 1475 MHz @ 1150 mV + 1950 MHz @ 1000 mV 5 dk temiz; max doğrulanmış profil.
- 1500 MHz çekirdek / 2000 MHz bellek hâlâ kararsız; 1475/1950 tavan.

## Manuel OD komutları
```bash
OD=/sys/class/drm/card1/device/pp_od_clk_voltage
echo "s 7 1475 1150" | sudo tee $OD
echo "m 2 1950 1000" | sudo tee $OD
echo "c" | sudo tee $OD
cat $OD
```

Sıfırlama:
```bash
echo "r" | sudo tee /sys/class/drm/card1/device/pp_od_clk_voltage
echo "c" | sudo tee /sys/class/drm/card1/device/pp_od_clk_voltage
```

## Servis
`/usr/local/sbin/rx570-tune` önce `/var/lib/rx570/pp_table_tuned.bin`ı yazar, 1 sn bekler, sonra:
```bash
echo "s 7 1475 1150" > "$od"
echo "m 2 1950 1000" > "$od"
echo "c" > "$od"
```
uygular. `pp_od_clk_voltage` yoksa (kernel parametresi kaldırılmışsa) sadece pp_table uygulanır ve loga uyarı yazılır.

## Uyarılar
- 1500 MHz / 2000 MHz bellek kullanmayın; test edildi, kararsız.
- Max doğrulanmış: 1475/1950; efficiency: 1450/1900. 140 W tavan.
- 140 W üstüne çıkmayın; VRM sıcaklığı okunamıyor.
- 4K + OC doğrulanmadı; 1440p hedef.
- Herhangi bir hang durumunda güç düğmesi; VBIOS flaşlanmadığı için servis boot'ta güvenli profili uygular.
- `pp_table` içindeki `usVddcOffset` (-25 mV denendi) SVID2 gerilimini değiştirmedi; gerçek voltaj için OD şart.
