# RX 570 maksimum performans (Level 5)

> Arşiv notu: Bu, ilk çalışmanın Türkçe teknik notudur. Güncel İngilizce özet, kurulum ve LLM sonuçları için [README.md](../../README.md) ve [docs/LLM.md](../LLM.md) dosyalarına bakın. Binary VBIOS/pp_table dosyaları bilerek repoya konmadı.

Tarih: 2026-12-04
Kart: **Gigabyte GV-RX570GAMING-4GD-MI** (Polaris 20, 4 GB Hynix, 2048 SP)
PCI: `1002:67df`, subsystem `1458:2304`
Not: Kart RX 550 değil; lspci/ROCm/VBIOS kimliği RX 570.

## Doğrulanmış profiller

| | Stok | **Max (aktif)** | Efficiency |
|---|---|---|---|
| Çekirdek (SCLK) | 1244 MHz | **1475 MHz @ 1150 mV** | 1450 MHz @ 1100 mV |
| Bellek (MCLK) | 1750 MHz | **1950 MHz @ 1000 mV** | 1900 MHz @ 950 mV |
| PPT / güç limiti | 90 W | **140 W** | 140 W |
| Fan | 20/40/60% @ 40/65/85 °C | 25/45/70% @ 40/60/75 °C | aynı |
| 5 dk 1440p | - | **110 W, 68 °C, fan 1760** | 99 W, 68 °C, fan 1460 |
| Durum | - | **5 dk temiz, 0 GPU hatası** | 5 dk temiz |

- **Max:** 1475/1950 @ 1150/1000, 140 W. 1500 MHz çekirdek ve 2000 MHz bellek bu kartta kararsız; 1475/1950 doğrulanmış tavan.
- **Efficiency:** 1450/1900 @ 1100/950, 140 W. Daha düşük güç, aynı sıcaklık; max'a göre ~%1.7 çekirdek / ~%2.6 bellek daha yavaş.
- VBIOS flaşlanmadı; tümü runtime `pp_table` + OverDrive.

## ReBAR (açıldı)

- BIOS'ta **Above 4G Decoding** açıldı; "Re-Size BAR Support" seçeneği yoktu, **gerekmedi**.
- `amdgpu.rebar=1` + Above 4G ile BAR0 **4GB**:
  - `lspci`: `Region 0 ... [size=4G]`
  - `dmesg`: `Detected VRAM RAM=4096M, BAR=4096M`
  - `mem_info_vis_vram_total=4294967296` (4GB tamamı CPU'ya görünür)
- 4GB VRAM'de SAM/ReBAR kazancı oyuna göre değişir; genelde küçük.

## Idle MCLK governor

- Çoklu monitör (DP 1080p144 + HDMI 1080p) yüzünden sürücü boşta MCLK'ı 1950'de tutuyordu.
- Governor 10 sn boşta OD MCLK tavanını **1000/950 mV**'a çeker; `pp_dpm_mclk` **300 MHz** olur; güç **~10 W**, sıcaklık 47-50 °C.
- GPU yükü %50 veya bellek %60 üstüne çıkınca 1 sn içinde **1950/1000 mV**'a döner; yükte 110-112 W, 60-68 °C.
- Servis: `rx570-mclk-governor.service`; log: `/var/log/rx570-mclk-governor.log`.

## Kurulu servis ve parametreler

- `rx570-tune.service` — açılışta `pp_table` + OD gerilimlerini uygular; enabled/active.
- `rx570-mclk-governor.service` — boşta 1000/950, yükte 1950/1000; enabled/active.
- `/etc/systemd/system-sleep/rx570-tune` — uykudan dönüşte tabloyu/OD'yi tekrar uygular.
- `/usr/local/sbin/rx570-tune` — `pp_table` + OD: `s 7 1475 1150`, `m 2 1950 1000`.
- `/usr/local/sbin/rx570-mclk-governor` — idle/load MCLK governor.
- `/var/lib/rx570/pp_table_tuned.bin` — 1475/1950/140 W tablosu (MD5 `94b76fd72b4a5638445529e0f8a711b3`).
- `/var/lib/rx570/pp_table_orig.bin` — orijinal tablo.
- Kernel: `amdgpu.ppfeaturemask=0xfff7ffff`, `amdgpu.rebar=1` (mevcut kernel).

Kontrol:

```bash
systemctl status rx570-tune rx570-mclk-governor
cat /sys/class/drm/card1/device/pp_od_clk_voltage
cat /sys/class/drm/card1/device/pp_dpm_sclk
cat /sys/class/drm/card1/device/pp_dpm_mclk
cat /sys/class/drm/card1/device/hwmon/hwmon2/power1_cap
cat /sys/class/drm/card1/device/mem_info_vis_vram_total
sudo lspci -vv -s 0a:00.0 | grep -A2 'Resizable BAR'
```

Beklenen: `7: 1475MHz 1150mV`, boşta `2: 1000MHz 950mV`, yükte `2: 1950MHz 1000mV`, `power1_cap=140000000`, `vis_vram=4294967296`, BAR0 4GB.

## Geri alma

Anında stok (reboot'a kadar):

```bash
sudo systemctl disable --now rx570-tune.service rx570-mclk-governor.service
sudo rm -f /etc/systemd/system-sleep/rx570-tune
sudo sh -c 'cat /var/lib/rx570/pp_table_orig.bin > /sys/class/drm/card1/device/pp_table'
```

Tamamen stok (OD + ReBAR dahil):

```bash
sudo grubby --update-kernel=ALL --remove-args="amdgpu.ppfeaturemask"
sudo grubby --update-kernel=ALL --remove-args="amdgpu.rebar=1"
sudo reboot
```

VBIOS flaşlanmadığı için en kötü durumda reboot stok döndürür.

## Profil değiştirme

```bash
cd /path/to/rx570-4gb-2026
python3 scripts/rx570_tune.py --sclk 1450 --mclk 1900 --power 140 --fan aggressive --out /tmp/pp_new.bin
sudo install -m 644 /tmp/pp_new.bin /var/lib/rx570/pp_table_tuned.bin
sudoedit /etc/default/rx570-tune   # RX570_SCLK, RX570_MCLK ve gerilimleri güncelle
sudo systemctl restart rx570-tune.service rx570-mclk-governor.service
```

Dikkat: `rx570-tune` ve governor, `/etc/default/rx570-tune` içindeki `RX570_*` değerlerini okur. Tabloyu üretirken kullandığınız clock/voltaj değerleriyle bu dosyadaki değerler aynı olmalı. `--vdd-offset` pp_table offseti bu kartta SVID2 gerilimini değiştirmedi; gerçek voltaj için OD kullanın.

## Yazılımsal fallback paketi

- **AV1:** CPU `dav1d`/SVT-AV1; GPU'da AV1 donanımı yok. `test_media.sh` AV1 örneği üretip `mpv --hwdec=no` ile test eder.
- **HDR tone mapping / 4:2:2 decode:** `mpv` `gpu-next` + libplacebo + Vulkan; `~/.config/mpv/mpv.conf`; HDR10 tone mapping GPU shader'da, 4:2:2/AV1 decode CPU'da. `test_media.sh` üç örneği üretir ve ekran görüntüsü alır.
- **FSR 1:** `vkbasalt` (`~/.config/vkbasalt.conf`) veya `gamescope -F fsr`; Steam başlatma seçenekleri.
- **FSR 2/3/FG:** `OptiScaler`/`lsfg-vk` Windows/Proton tarafında; resmi AFMF ve FSR 4 yok.
- **ROCm/OpenCL:** Mesa Rusticl (`opencl_test.sh`, `RUSTICL_ENABLE=radeonsi`); resmi gfx803 desteği yok. `clinfo` ile GPU OpenCL doğrulanır.
- **AI:** `llm/build-llama-vulkan.sh`; llama.cpp Vulkan backend. Qwen2.5 1.5B Q4_K_M: 90 t/s generation. Qwen3.5-4B-Artemis Q4_K_M: 16K q8_0 + `-fa on` ile **33.26 t/s**; ayrıntılar [LLM.md](../LLM.md).
- **DX12 Ultimate:** VKD3D-Proton/Proton; `VKD3D_CONFIG`; mesh/RT/VRS donanımda yok, oyun bazlı emülasyon.
- **CU/HDMI 2.1/DP 2.1/DSC/PCIe 4/5:** donanım; yazılım yaması yok.

**Doğrulananlar**
- OpenCL/Rusticl: **32 CU, 1475 MHz, OpenCL 3.0, gfx803**; `opencl_test.sh` / `clinfo`.
- HDR10, 4:2:2 10-bit ve AV1: `mpv --vo=null` ile 10 frame hatasız decode; AV1 örneği `libsvtav1` ile üretildi.
- GPU tone mapping: `~/.config/mpv/mpv.conf` (`gpu-next`, Vulkan, BT.2390); masaüstünde `mpv` ile.
- FSR 1: `vkbasalt`, `gamescope`, `mangohud`, `gamemode` kurulu; Steam yok, kurulunca `%command%` ile.
- VKD3D: Fedora'da `vkd3d` paketi yok; Steam/Proton `VKD3D_CONFIG` ile; DX12 Ultimate kısmi.
- AI: llama.cpp Vulkan; Qwen2.5 1.5B Q4_K_M **prompt 363 t/s, generation 90 t/s**; Qwen3.5-4B-Artemis 16K q8_0 **33.26 t/s**; 4GB VRAM.

## Sınırlar

- **1500 MHz çekirdek ve 2000 MHz bellek kararsız**; test edildi, reddedildi. 1475/1950 doğrulanmış tavan.
- **140 W üstüne çıkmayın**; VRM sıcaklığı yazılımdan okunamıyor. Gerçek tüketim max profilde ~110 W.
- **4K + OC doğrulanmadı**; 1440p hedef.
- 5 dk test güçlü gösterge; her oyun için garanti değil. Çökme olursa 1450/1900 efficiency profiline düşürün.
- **32 CU / 2048 SP**: 4 CU kapalı ve büyük olasılıkla fuse. VBIOS flaşıyla shader açma denenmedi; tek BIOS riski yüksek.
- **VBIOS flaşı yapılmadı.** Kalan tek performans kaldıracı memory timing flash'ı; recovery (BIOS switch/programmer) gerekli.
- CU unlock, AV1, DX12 Ultimate, HDMI 2.1/DP 2.1/DSC, PCIe 4/5, HDR tone mapping donanım; flash çözmez. FSR/ROCm/4:2:2 decode yazılımsal fallback.

## Dosyalar

Bu repoda binary yok; tablo kartın kendi `pp_table` dosyasından üretilir.

- `scripts/rx570_tune.py` - tablo üretici
- `scripts/rx570-tune` + `systemd/rx570-tune.service` - boot/resume uygulaması
- `scripts/rx570-mclk-governor` + `systemd/rx570-mclk-governor.service` - idle MCLK governor
- `scripts/parse_pp.py` - PowerPlay ayrıştırıcı
- `scripts/sample.sh` - yük/sıcaklık örnekleyici
- `llm/` - Vulkan llama.cpp, model indirme, 16K başlatma ve benchmark
- `README.md`, `ANALYSIS.md`, `OD_TUNING.md` - detaylar
