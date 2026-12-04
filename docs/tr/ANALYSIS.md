# RX 570 VBIOS / PowerPlay / OverDrive reverse engineering

> Arşiv notu: Bu, ilk çalışmanın Türkçe teknik notudur. Güncel özet ve kurulum için [README.md](../../README.md) ve [TUNING.md](../TUNING.md) dosyalarına bakın. VBIOS/pp_table binary dosyaları repoya konmadı.

## 1. Kimlik

| Alan | Değer |
|---|---|
| Model | Gigabyte GV-RX570GAMING-4GD-MI |
| PCI | `1002:67df` (Ellesmere/Polaris 20), subsystem `1458:2304` |
| VBIOS | `ATOMBIOSBK-AMD VER015.050.002.001.000000`, build `390103`, 2017/07/04 |
| VBIOS string | `GV-RX570GAMING-4GD-MI/F1/05E6`, `GBT_POLARIS20_HYNIX_4G_C_F1_4G_MI` |
| Bellek | 4 GB GDDR5, Hynix H5GC4H24AJR, 256-bit |
| Shader | 32 aktif CU / 2048 SP (`SE 4, SH per SE 1, CU per SH 9, active_cu_number 32`) |
| Sürücü | amdgpu 3.64.0, Linux 7.3.6-100.fc43 |

`vbios_version` sysfs değeri `xxx-xxx-xxx`; pazarlama stringi placeholder. Gerçek sürüm ATOM stringinde. `MI` ibaresi ve 90 W limiti, kartın madencilik varyantı olduğunu düşündürüyor.

## 2. VBIOS imajı

- `vbios.rom` 118784 bayt; `55 AA`, 0x48'de ATOM ROM header pointer (0x21E), 0x222'de `ATOM`.
- Stringler: `POLARIS20`, `GDDR5`, `GV-RX570GAMING-4GD-MI/F1/05E6`, `GBT_POLARIS20_HYNIX_4G_C_F1_4G_MI`.
- VBIOS flaşlanmadı; tüm değişiklikler runtime `pp_table` + OD.

## 3. PowerPlay tablosu (v7.1)

`/sys/class/drm/card1/device/pp_table` 833 bayt:

| Alan | Değer |
|---|---|
| `usStructureSize` | 833 (0x341) |
| Format/content rev | 7 / 1 |
| `ucTableRevision` / `usTableSize` | 0 / 77 (0x4D) |
| Golden PPID / revision | 1685 / 10351 |
| Format ID | 25 |
| Platform caps | `0x01028000` |
| OD SCLK / MCLK limiti | 2000 / 2250 MHz |
| `usPowerControlLimit` | 50 (±%50 TDP) |
| Alt tablolar | state 0x4D, VDDC 0x77, VDDGFX 0xF9, SCLK 0x13B, MCLK 0x1B5, MM 0x1DE, fan 0x2A1, thermal 0x298, PowerTune 0x2D1, VCE 0x306, PCIe 0x320, GPIO 0x33A |

### PowerTune (0x2D1, rev 4)

| Alan | Değer |
|---|---|
| TDP | 120 W |
| TDC | 79 A |
| Battery / small power | 90 / 90 W |
| **`usMaximumPowerDeliveryLimit`** | **90 W** (stok) |
| Boost power limit | 150 W |
| Tjmax | 90 °C |
| Software shutdown | 94 °C |
| Hotspot limit | 105 °C |
| Clock stretch | 2 |
| VR VDDC / MVDD limit | 115 / 115 °C |

Kritik kilit: hwmon `power1_cap` stokta 90 W. Sürücü `smu7_set_power_limit()` ile `usMaximumPowerDeliveryLimit` değerini `PPSMC_MSG_PkgPwrSetLimit` olarak SMU'ya gönderiyor. TDP 120 W ve boost 150 W kâğıt üstünde; gerçek tavan 90 W. Bu, `MI` madencilik BIOS'unun verimlilik limiti.

### SCLK DPM (0x13B, Polaris record 15 bayt)

| # | MHz | VDD index | Offset |
|---|---|---|---|
| 0 | 300 | 0 | 0 |
| 1 | 588 | 1 | -26 mV |
| 2 | 952 | 2 | -26 mV |
| 3 | 1041 | 3 | -26 mV |
| 4 | 1106 | 4 | -26 mV |
| 5 | 1168 | 5 | -26 mV |
| 6 | 1209 | 6 | -26 mV |
| 7 | 1244 | 7 | 0 |

### MCLK DPM (0x1B5, 13 bayt)

| # | MHz | VDD index | VDDCI | MVDD |
|---|---|---|---|---|
| 0 | 300 | 0 | 800 mV | 1000 mV |
| 1 | 1000 | 8 | 850 mV | 1000 mV |
| 2 | 1750 | 10 | 900 mV | 1000 mV |

### Gerilim tabloları

- VDDC lookup 16 kayıt: 750, 800, 850, 900, 950, 1000, 1050, 1100, 1150 mV. 1-7 arası kayıtlar `0xFF02`-`0xFF08` sanal gerilim ID'leri; gerçek mV EVV/SVID2 tablosundan gelir.
- VDDGFX lookup 8 kayıt: 900 mV + sanal ID'ler.
- Yük altında stok VDDGFX **1150 mV**; final OD ile **1100 mV**.
- `usVddcOffset` alanı SVID2 yolunda gerçek SMC gerilimini değiştirmedi: -25 mV pp_table offseti denendi, `amdgpu_pm_info` hâlâ 1150 mV gösterdi. Gerçek undervolt yalnızca OD ile mümkün.
- `Failed to populate edc leakage registers!` uyarısı bu VBIOS'ta leakage/EVV tarafının eksik olmasından; kritik değil.

### Fan / thermal (0x2A1, rev 9)

| Alan | Stok | Final |
|---|---|---|
| Tmin / Tmed / Thigh | 40 / 65 / 85 °C | 40 / 60 / 75 °C |
| PWM min/med/high | 20 / 40 / 60% | 25 / 45 / 70% |
| Tmax | 109 °C | 90 °C |
| PWM max | 100% | 100% |
| RPM max (VBIOS) | 3000 | 3000 |
| Hedef sıcaklık | 73 °C | 68 °C |
| Zero-RPM | açık (44/49 °C) | açık |
| Thermal controller | type 23, 0-3700 RPM | aynı |

## 4. OverDrive derin dalış

Kernel parametresi `amdgpu.ppfeaturemask=0xfff7ffff` ile `PP_OVERDRIVE_MASK (0x4000)` açıldı. `pp_od_clk_voltage` arayüzü:

```
OD_SCLK:
0:  300MHz   750mV
1:  588MHz   765mV
2:  952MHz   912mV
3: 1041MHz   981mV
4: 1106MHz  1037mV
5: 1168MHz  1106mV
6: 1209MHz  1150mV
7: 1450MHz  1100mV   <- final
OD_MCLK:
0:  300MHz   750mV
1: 1000MHz   800mV
2: 1900MHz   950mV   <- final
OD_RANGE:
SCLK: 300-2000 MHz
MCLK: 300-2250 MHz
VDDC: 750-1150 mV
```

- OD tablosu, servis `pp_table`ı yazdıktan sonra 1450/1900 clocklarını ve gerçek mV değerlerini gösteriyor.
- `s 7 1450 1100` çekirdek, `m 2 1900 950` bellek; `c` commit.
- `smu7_check_clk_voltage_valid()` voltajı 750-1150, clockları 300-2000/2250 aralığında doğruluyor.
- Servis, `pp_table` yazımından sonra OD satırlarını uygular; uyku dönüşünde tekrar eder.

### Test matrisi

| Ayar | Sonuç |
|---|---|
| 1450 @ 1150, 1850 @ 900 | 60 sn temiz; 105 W, 65 °C |
| 1450 @ 1100, 1850 @ 900 | 60 sn temiz; 94 W, 61 °C |
| 1450 @ 1075 | ~20 sn sonra ring timeout, soft reset |
| 1500 @ 1150, 1850 @ 900 | ~10 sn sonra ring timeout, soft reset |
| 1450/1900 @ 1100/950 | **5 dk temiz**; 99 W, 66-68 °C, fan ~1460-1540 |
| 1450/2000 @ 1100/1000 | ~2.5 dk sonra ring timeout, soft reset |
| 1500/1900 @ 1150/900 | 4K yükte GPU hang; manuel güç döngüsü |

Sonuç: çekirdek tavanı **1450 MHz @ 1100 mV**, bellek tavanı **1900 MHz @ 950 mV**. 1500 çekirdek ve 2000 bellek bu kartta kararlı değil.

## 5. Profiller

> **Max final (2026-12-04): 1475/1950 @ 1150/1000, 140 W; 5 dk 1440p temiz, 110 W, 68 °C, fan 1760, 0 hata.** Aşağıdaki 1450/1900 tablosu efficiency profilidir; max detayı bölüm 11'de.

| Alan | Stok | Final |
|---|---|---|
| `usMaximumPowerDeliveryLimit` | 90 W | **140 W** |
| `usBoostPowerLimit` | 150 W | 150 W |
| Son SCLK | 1244 MHz | **1450 MHz** |
| Son MCLK | 1750 MHz | **1900 MHz** |
| SCLK 7 voltajı | 1150 mV | **1100 mV** (OD) |
| MCLK 2 voltajı | 900 mV | **950 mV** (OD) |
| Fan | 20/40/60% | 25/45/70% |
| Tjmax / shutdown / hotspot | 90 / 94 / 105 °C | aynı |

Gerçek tüketim 1450/1900'de ~99 W; 140 W sadece tavan. 140 W üstü VRM sıcaklığı izlenemediği için önerilmez.

## 6. Kararlılık / çökme geçmişi

- 1500/1900 4K: `ring gfx timeout`, `VM_CONTEXT1_PROTECTION_FAULT`, `device wedged`; `amdgpu-reset-dev` D-state; manuel güç döngüsü.
- 1500/1850 1440p: ~10 sn, ring timeout + soft reset.
- 1450 @ 1075: ~20 sn, ring timeout + soft reset.
- 1450/2000: ~2.5 dk, ring timeout + soft reset.
- Tüm bu çökmeler runtime OD ayarlarıydı; servis boot'ta güvenli 1450/1900/1100/950'yi uygular.
- VBIOS flaşlanmadığı için güç döngüsü sonrası stok VBIOS'a dönüş mümkün.

## 7. Shader / CU kilidi

`active_cu_number 32`, 4 SE × 9 CU = 36 konum. 4 CU kapalı. Bu kartta kapalı CU'lar büyük olasılıkla fuse ile ayrılmış; VBIOS flaşıyla açılamaz. RX 580 BIOS flaşı denensin diye bir öneri yok: tek BIOS, geri dönüş riski ve 4 CU'nun fiziksel sağlamlığı belirsiz. Shader unlock **denenmedi**.

## 8. Kanıt, çıkarım, bilinmeyen

**Gözlem:**
- VBIOS stringleri, 118784 baytlık döküm, 833 baytlık PowerPlay tablosu.
- `usMaximumPowerDeliveryLimit=90`, `usBoostPowerLimit=150`, OD limitleri 2000/2250.
- hwmon `power1_cap`: stok 90000000, final 140000000.
- OD tablosu: 1450/1100, 1900/950; `amdgpu_pm_info` 1100 mV.
- 5 dk 1450/1900 testi: 99 W, 66-68 °C, 0 hata.
- dmesg: `active_cu_number 32`.
- Çoklu monitör idle MCLK 1900 MHz; governor ile 300 MHz / 9.9 W; yükte 1900 / 100 W.
- ReBAR: Above 4G + `amdgpu.rebar=1` sonrası BAR0 **4GB**, `vis_vram=4GB`, `dmesg BAR=4096M`.

**Çıkarım:**
- `MI` + 90 W, madencilik BIOS'u.
- 4 CU fuse'lu; VBIOS flaşı shader açmaz.
- 1500/2000 sınırları silikon/bellek kararlılığı; 1450/1900 sweet spot.

**Bilinmeyen:**
- VBIOS flaşı ile CU açmanın mümkün olup olmadığı (denenmedi).
- Her oyunda uzun vadeli kararlılık (5 dk güçlü gösterge, garanti değil).
- VRM sıcaklığı (okunamıyor).
- 1475 MHz çekirdek / 1950 MHz bellek denenmedi; 1500/2000 başarısız olduğu için riskli.

## 9. Idle multi-monitor MCLK (çözüldü)

- Bağlı: DP-1 1920x1080@143.88 + HDMI 1920x1080. Boşta sürücü MCLK'ı **1900 MHz**'de tutuyordu.
- `power_dpm_force_performance_level=low`: SCLK 300'e düştü, MCLK yine 1900'de kaldı. Yani kısıt DPM governor değil, çoklu monitör display policy'si.
- OD ile MCLK tavanını 1000 yapınca (`m 2 1000 950`) mevcut MCLK **300 MHz**'e düştü; 1080p144 + 1080p oturumu ayakta kaldı.
- `rx570-mclk-governor.service`:
  - 10 sn boşta → OD MCLK ceiling 1000; `pp_dpm_mclk` 300.
  - GPU busy ≥50% veya mem busy ≥60% → 1 sn içinde 1900.
  - Ölçüm: boşta **9.9 W, 44 °C**; yükte **100 W, 59-63 °C**; eski boşta 27 W/54 °C.
  - Log: `/var/log/rx570-mclk-governor.log`.
- Bu bir sürücü/display politikası; aynı etki kernel'de mclk switching patch'iyle de yapılabilir. Governor, VBIOS flaşı gerektirmeyen runtime çözüm.

## 10. ReBAR (açıldı)

- `lspci`: Physical Resizable BAR var; başlangıçta BAR0 **256MB**, supported 256MB/512MB/1GB/2GB/**4GB**.
- `amdgpu.rebar=1` mevcut kernel girdisine eklendi. BIOS'ta sadece **Above 4G Decoding** açıldı; "Re-Size BAR Support" seçeneği yoktu ve gerekmedi.
- Reboot sonrası:
  - `lspci`: `Region 0: Memory at 500000000 ... [size=4G]`
  - `dmesg`: `Detected VRAM RAM=4096M, BAR=4096M`
  - `mem_info_vis_vram_total=4294967296`
- Yani Linux kernel'i PCIe Resizable BAR capability'sini kendisi 4GB'a büyüttü. CPU 4GB VRAM'in tamamını görüyor (SAM/ReBAR).
- Load test: 1450/1900, 109.8 W, 51 °C, 0 GPU hatası. 4GB VRAM'de kazanç oyuna göre değişir; genelde küçük.

## 11. Final max 1475/1950 (2026-12-04)

- 1475 MHz @ 1150 mV, 1950 MHz @ 1000 mV, 140 W, fan 25/45/70%.
- 60 sn: 112 W, 65 °C; **5 dk 1440p: 110-112 W, 68 °C, fan 1760, 0 GPU hatası**.
- 1500 MHz @ 1150 ve 2000 MHz @ 1000 kararsız (ring timeout); 1475/1950 doğrulanmış tavan.
- Governor: boşta 1000/950 (DPM 300, ~10 W); yükte 1950/1000; servis aktif.
- Efficiency alternatifi: 1450/1900 @ 1100/950, 5 dk temiz, 99 W, 68 °C.

## 12. Dosya özetleri

| Dosya | MD5 |
|---|---|
| `vbios.rom` | `3bdefc37fde171e0c2815c088e5d751a` |
| `pp_table_orig.bin` | `07ea89260603528825c175d233802c17` |
| `pp_table_1475_1950.bin` | `94b76fd72b4a5638445529e0f8a711b3` |
| `/var/lib/rx570/pp_table_tuned.bin` | `94b76fd72b4a5638445529e0f8a711b3` |
| `pp_table_1450_1900.bin` (efficiency) | `0f3aa9151418f32d9f8501c82b616f94` |

## 13. Yazılımsal fallback paketi

- **AV1:** CPU `dav1d`/SVT-AV1; GPU'da AV1 bloğu yok. `test_media.sh` AV1 örneği üretip `mpv --hwdec=no` ile test eder.
- **HDR/4:2:2:** `mpv` `gpu-next` + libplacebo + Vulkan; HDR tone mapping GPU shader'da; 4:2:2/AV1 decode CPU'da. `~/.config/mpv/mpv.conf`.
- **FSR 1:** `vkbasalt`/`gamescope`; **FSR 2/3/FG:** `OptiScaler`/`lsfg-vk` (Windows/Proton); AFMF/FSR4 yok.
- **ROCm/OpenCL:** Mesa Rusticl (`RUSTICL_ENABLE=radeonsi`, `opencl_test.sh`); resmi gfx803 yok.
- **AI:** `llm/build-llama-vulkan.sh`; llama.cpp Vulkan, Qwen2.5 1.5B Q4_K_M. Qwen3.5-4B-Artemis 16K q8_0: 33.26 t/s; ayrıntılar [LLM.md](../LLM.md).
- **DX12 Ultimate:** VKD3D-Proton; mesh/RT/VRS donanım yok; oyun bazlı.
- **CU/HDMI 2.1/DP 2.1/DSC/PCIe 4/5:** donanım; yazılım yok.

**Doğrulama:** OpenCL/Rusticl `clinfo`: 32 CU, 1475 MHz, OpenCL 3.0, gfx803. HDR10/4:2:2/AV1 `mpv --vo=null` 10 frame, 0 hata; AV1 `libsvtav1` ile üretildi. GPU tone mapping `~/.config/mpv/mpv.conf`. FSR 1 araçları kurulu; Steam yok. VKD3D Fedora paketi yok, Steam/Proton. llama.cpp Vulkan testi: Qwen2.5 1.5B Q4_K_M, prompt 363 t/s, generation 90 t/s (4GB VRAM).
