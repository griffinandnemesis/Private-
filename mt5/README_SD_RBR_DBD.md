# PAC ZONE EA v3.10 (MetaTrader 5) + Panel Kontrol

EA Supply & Demand untuk MT5 dengan strategi **PAC (Pivot And Control)** dari materi *Gold Scalping Intensive* Day 1–5. Dibuat untuk **XAUUSD**, dipasang di chart **M1**.

- **Control** = base yang mengontrol harga. Harus berupa **RBR** (lantai / Floor, area Buy) atau **DBD** (atap / Ceiling, area Sell). Wick ikut dihitung.
- **Pivot** = pantulan V (buy) atau Λ (sell) yang menyentuh control. Base yang sudah menghasilkan pivot adalah control yang benar.
- Sell Limit dan Buy Limit berlapis dipasang **otomatis** (AUTO ON) atau **manual** lewat tombol di panel. Setiap order langsung membawa TP dan SL.

## 0. Aturan PAC yang dijalankan EA

| Aturan dari materi | Implementasi di EA | Input |
|---|---|---|
| TF hanya M1, M2, M3, M5. Mulai dari M1; jika area jauh, naik ke M5. Jika M5 juga jauh: "ngopi dulu" | Zona dicari di semua TF dalam daftar. Pasangan atap/lantai diambil dari TF terkecil yang **dekat** dengan harga. Jika semua jauh, EA tidak entry (status "ngopi dulu"). | `InpTFList`, `InpNearMaxPips` |
| Ambil zona **original** (RBR datang dari bawah, DBD datang dari atas). Reaction (DBR/RBD) = agresif | Arah leg-in dicek. Zona reaction hanya dipakai jika diizinkan. | `InpAllowReaction` |
| "Kalau banyak DBD, ambil yang ada pivotnya" | Jika ada zona yang sudah punya pivot, zona tanpa pivot dilewati | `InpPreferPivot`, `InpRequirePivot` |
| Zona berjauhan: ambil yang terdekat. Berdekatan: digabung | Zona terdekat ke harga dipilih, lalu zona yang berdempetan digabung | `InpZonePick`, `InpMergeGapATR` |
| Zona maksimal hari ini / kemarin | Zona lebih lama dari batas hari tidak dipakai | `InpZoneMaxDays` |
| Distal (Ceiling/Floor) tersentuh = area **gugur** | Zona yang distalnya sudah tersentuh dibuang, lalu EA mencari area baru | - |
| "Perlu terus update, kalau berubah ganti pending order" | Selama belum ada posisi, setiap candle baru zona dideteksi ulang. Jika berubah, pending dihapus dan dipasang ulang. | `InpUpdateBetterZone` |
| Buffer zone = **30% lebar area** di luar distal | CL = 7.5% range (= 30% × 25%) | `InpCLPct` |
| Cut loss hanya jika **body candle close** melewati CL, di **TF yang sama** dengan PAC | `CL_CANDLE_CLOSE` memakai TF zona (bukan TF chart) | `InpCLMode` |
| SL hanya pengaman, minimal 1:1 lebar area | SL broker 33.5% range = 1.34× lebar area | `InpSLPct` |
| Lot "ketahanan 5000 pips per layer": balance / 50.000 | Mode lot **TAHAN** (default). 1000 USD → 0.02 lot; 5000 USC → 0.10 lot | `InpLotMode`, `InpDurPips` |
| Lot sama di semua layer, 3–6 layer cukup | Default 5 layer, pengali `1` | `InpLayers`, `InpMultList` |
| Rugi CL sebaiknya 3–5% per plan | Panel menampilkan **CL ~x%** (oranye jika > 5%) | - |
| Area ideal 50–70 pips. > 100 pips: kecilkan lot / maks 3 layer | Area > 100 pips: lot dikali 0.5 | `InpAreaWidePips`, `InpWideLotFactor` |
| Area > 200 pips atau > 20% ATR Daily: jangan diambil, atau ambil setengah yang lebih dalam | `WIDE_SKIP` (default) atau `WIDE_HALF` (layer hanya di setengah area yang lebih dalam) | `InpAreaMaxPips`, `InpAreaMaxDATRPct`, `InpTooWideMode` |
| TP di tengah, atau sebelum **opposing zone** terdekat | `TP_MIDDLE` (default) atau `TP_OPPOSING` (TP sebelum zona lawan dari semua TF) | `InpTPMode`, `InpOppOffsetPips` |
| Semua layer terisi: TP pindah ke proximal | Jika layer > 3 dan layer terakhir terisi, TP semua posisi pindah ke Entry (proximal) | `InpTPShiftEnable`, `InpTPShiftMinLayers` |
| Re-entry dianjurkan | Setelah TP, layer di zona yang sama dipasang lagi selama zona masih hidup | `InpReuseZone` |
| Maksimal 3 pantulan; sesudahnya tidak entry, atau hanya 2 layer terakhir dengan lot kecil ("tiket nonton") | Pantulan di garis Entry dihitung. Pada batas: `TOUCH_SKIP` atau `TOUCH_LAST2` | `InpMaxTouches`, `InpTouchMode`, `InpLast2LotFactor` |
| **Trending**: jika salah satu atap/lantai tidak ada, entry searah trend saja, TP 1:1 lebar area | Hanya satu sisi yang dipasang. Atap/lantai lawan dibuat **virtual** = 4× tinggi base, sehingga TP tengah = 1:1 lebar area (sesuai contoh Day 5) | `InpTrendSingleSide` |
| Tidak trading 30 menit sebelum/sesudah berita high impact USD | Filter berita (bagian 4a) | `InpUseNewsFilter` |

## 0. Perubahan v3.14 (ZigZag di chart)

- Garis ZigZag (hitam) + titik puncak/lembah (biru) digambar di chart, dengan setelan yang sama dengan yang dipakai EA untuk pivot: Depth 5 / Deviation 2 / Backstep 2, pada TF chart yang dibuka.
- ON / OFF di setting: grup **6. TAMPILAN** -> `InpShowZigZag`.
- Titik paling akhir masih bisa bergeser (repaint) sampai titik berlawanan terbentuk, sama seperti indikator ZigZag bawaan MT5. EA sendiri hanya memakai titik yang sudah tetap.
- Saat backtest tanpa Visual mode, ZigZag tidak digambar (supaya tester tetap cepat).

## 0. Perubahan v3.13 (setting diringkas)

Jendela setting sekarang hanya berisi 36 input dalam 6 grup (37 sejak v3.14):

1. **UTAMA**: AUTO, Sell/Buy on-off, Magic.
2. **LOT & LAYER**: mode lot, jumlah layer, pengali, lot FIXED / % RISK / TAHAN, lot maks, ukuran pip.
3. **LEVEL**: Entry 25%, TP 50%, Cut Loss, Stoploss, range minimal.
4. **ZONA RBR / DBD**: daftar TF, zona reaction, wajib pivot, maks sentuhan, mode trend, umur zona.
5. **FILTER**: spread, berita, jam trading, batas rugi harian.
6. **TAMPILAN**: panel, skala, tampilkan semua zona, ZigZag ON/OFF (v3.14), zona waktu.

Input lain (deteksi base/leg, ZigZag, warna, dsb.) dikunci di kode dengan nilai yang sama seperti v3.12, jadi hasil trading tidak berubah. Input yang dikunci dan disebut di bagian lain README ini tetap berlaku sebagai nilai tetap.

## 0. Perubahan v3.12 (alasan di panel)

- Jika tidak ada pasangan Ceiling/Floor, baris status panel menulis alasannya, contoh `S0/B2 | M1: tdk ada DBD (Ceiling)`:
  - `S0/B2` = jumlah zona Sell (DBD) / Buy (RBR) yang layak di semua TF;
  - setelah `|` = alasan pada TF pertama yang dicek (tdk ada DBD/RBR, range < min, harga di luar area, area terlalu lebar).
- Teks "Label" yang muncul di panel Running Trades / Events sudah diperbaiki.
- `InpMinRange` dalam satuan HARGA dan default 20.0 untuk XAUUSD. Untuk EURUSD isi mis. 0.0010 atau 0, kalau tidak EA tidak akan pernah menemukan pasangan.

## 0. Perubahan v3.11 (tampilan semua zona)

| Input | Default | Fungsi |
|---|---|---|
| `InpShowAllZones` | true | Gambar SEMUA zona hidup yang terdeteksi. Semua zona berupa area berwarna. Warna tegas + label tebal = layak dipakai EA; warna pudar + label abu-abu = ditolak filter, dengan alasannya: `(reaction)`, `(blm pivot)` atau `(sdh dipakai)`. Label: jenis, TF, jumlah pivot (mis. `RBD M1 p2 (reaction)`). Warna pudar diatur di `InpSupplyWeakColor` / `InpDemandWeakColor`. |
| `InpShowZonesMax` | 30 | Jumlah zona terdekat ke harga yang digambar (0 = semua). |
| `InpShowZonesChartTF` | false | true = hanya zona dari TF chart yang dibuka. |

Logika trading tidak berubah dari v3.10. Jika panel menulis "Menunggu zona DBD (Ceiling)", artinya tidak ada zona DBD original berpivot di atas harga, jadi EA tidak memasang order (pasangan Ceiling + Floor wajib ada karena mode trending off).

## 0a. Perubahan v3.10 (pivot ZigZag, mengikuti iScalp Pro)

| Input | v3.00 | v3.10 | Arti |
|---|---|---|---|
| `InpPivotMode` | - | **ZigZag** | Pivot = titik ZigZag V/Λ yang menyentuh base tanpa menembus distal. `PIVOT_BARS` = cara lama |
| `InpZZDepth` / `InpZZDeviation` / `InpZZBackstep` | - | **5 / 2 / 2** | Sama dengan setting ZigZag iScalp Pro |
| `InpPickLastPivot` | - | **true** | Pilih zona yang disentuh pivot terakhir |
| `InpRequirePivot` | false | **true** | Zona baru dipakai setelah terbukti menghasilkan pivot |
| `InpLegMaxBars` | 3 | **6** | Leg-out boleh sampai 6 candle sebelum close keluar base |
| `InpZoneLegWick` | - | **true** | Wick candle leg-out pertama ikut masuk zona |
| `InpMinRange` | 3 | **20** | Range minimal 20 USD = area minimal 50 pips |
| `InpTrendSingleSide` | true | **false** | Mode trend (satu sisi, atap/lantai virtual) dimatikan |
| `InpMaxTouches` | 3 | **1** | Zona hanya dipakai pada sentuhan pertama |
| `InpSLRiskMult` | - | 0 (off) | Isi 3 untuk SL gaya iScalp Pro: SL = Entry + 3 × (CL − Entry) |

Kombinasi ini adalah setting **N7** di `backtest/HASIL_SIMULASI.md`: di simulasi Sep–Des 2026 hasilnya +98% (PF 1.31), sedangkan v3.00 default −234%. Hasil itu belum teruji di periode lain.

**Default yang berubah dari v2.2:** layer 7 → **5**, pengali `1,1,1,2,2,3,3` → **`1`**, mode lot FIXED → **TAHAN 5000 pips**, deteksi kini multi-TF (`InpTF` diganti `InpTFList`).

## 1. Rumus level

`Range = Ceiling − Floor`

| Level | Rumus (default) | Diatur di |
|---|---|---|
| Stoploss Sell (SL broker) | Ceiling + 33.5% × Range | panel **SET** / `InpSLPct` |
| Cut Loss Sell | Ceiling + 7.5% × Range | panel **SET** / `InpCLPct` |
| Ceiling | High tertinggi base DBD, atau diisi manual | panel |
| Entry Sell | Ceiling − 25% × Range | panel **SET** / `InpEntryZonePct` |
| TP | Floor + 50% × Range | panel **SET** / `InpTPPct` |
| Entry Buy | Floor + 25% × Range | panel **SET** / `InpEntryZonePct` |
| Floor | Low terendah base RBR, atau diisi manual | panel |
| Cut Loss Buy | Floor − 7.5% × Range | panel **SET** / `InpCLPct` |
| Stoploss Buy (SL broker) | Floor − 33.5% × Range | panel **SET** / `InpSLPct` |

Contoh dari screenshot panel: Ceiling 3681.25 dan Floor 3667.91.
Hasilnya Entry 3677.92 / 3671.25, TP 3674.58, Cut Loss 3682.25 / 3666.91, Stoploss 3685.72 / 3663.44. Semuanya sama dengan screenshot.

### Jarak antar layer
- Layer dibagi **rata** dari garis Entry sampai Ceiling (Sell) atau Floor (Buy). Contoh: 10 layer di area selebar 3.34 menghasilkan jarak 3.34 ÷ 9 ≈ 0.371 antar order.
- Jika hanya **1 layer**, order diletakkan **tepat di garis Entry Sell / Entry Buy**.
- `InpLayerCoverPct` mengatur sebaran. Pada nilai 100, layer terakhir tepat di Ceiling/Floor. Pada nilai 80, layer terakhir di 80% kedalaman area.
- Jarak antar layer ditampilkan di baris status panel.

### Aturan pindah TP saat layer terakhir terisi
Jika jumlah layer **lebih dari 3** (`InpTPShiftMinLayers`) dan harga mencapai **layer terakhir** (dekat Ceiling/Floor) sampai layer itu terisi:
- TP **semua posisi** yang terbuka di sisi itu dipindah dari garis tengah ke **garis Entry**. Untuk Sell ke garis Entry Sell, untuk Buy ke garis Entry Buy.
- Posisi layer 1 tertutup sekitar impas, sedangkan layer yang lebih dalam (lot lebih besar) tertutup dengan profit. Dengan begitu posisi keluar lebih cepat saat harga berbalik.
- Stoploss dan Cut Loss tidak berubah.
- Jika saat TP mau dipindah harga ternyata sudah melewati garis Entry, posisi langsung ditutup.
- Panel menampilkan status `TP Sell -> Entry ...` atau `TP Buy -> Entry ...`.
- Matikan dengan `InpTPShiftEnable = false`.

### Cut Loss vs Stoploss (`InpCLMode`)
- **Stoploss** dikirim ke broker sebagai SL setiap order. Ini pengaman terakhir.
- **Cut Loss** dijalankan oleh EA sendiri:
  - `CL_CANDLE_CLOSE` (default): semua posisi di sisi itu ditutup jika ada candle yang **close** melewati garis CL. Wick yang sekadar menembus garis tidak memicu Cut Loss.
  - `CL_TOUCH`: posisi ditutup begitu harga menyentuh garis CL.
  - `CL_AS_SL`: garis CL langsung dipakai sebagai SL broker, dan garis Stoploss tidak dipakai.

## 2. Panel

```
[● AUTO ON]  PAC ZONE EA         M1 · 00:10  [Help] [-]
[%RISK][PIPS][FIXED][TAHAN] LAYERS : [▼][  5  ][▲]
Tahan pips [▼][ 5000 ][▲]  0.02 ~ 0.02 lot / layer
Mult/Layer : [1]          Total: 0.10 lot | CL ~2.1%
┌ ▲ BUY LIMIT ──────────┐ ┌ ▼ SELL LIMIT ─────────┐
│ Floor    [3667.91][A] │ │ Ceiling  [3681.25][A] │
│ Entry    [3671.25]    │ │ Entry    [3677.92]    │
│ Cut Loss [3666.91]    │ │ Cut Loss [3682.25]    │
│ Stoploss [3663.44]    │ │ Stoploss [3685.72]    │
│ TP       [3674.58]    │ │ TP       [3674.58]    │
│        [▲ BUY LIMIT]  │ │        [▼ SELL LIMIT] │
└───────────────────────┘ └───────────────────────┘
[ CLOSE ALL POSITIONS [0]                  ][SET]
[ DELETE PENDING ORDERS [14]                    ]
[ DELETE PO BUY [7]     ][ DELETE PO SELL [7]   ]
[✓] Unlock Lines   Setup siap
Range 13.34 | Jarak layer 0.83 | Spread 0.20 | CL: close M1
PAC M1 | S: ORI M1 piv1 t0/3 | B: ORI M1 piv2 t1/3 | Area 33p
● RUNNING TRADES                                [-]
● EVENTS HIGH IMPACT          Zona Waktu: WIB   [-]
  Filter berita ON: 30 mnt sebelum / 30 mnt sesudah
  Jum 20:30  USD  Nonfarm Payrolls
  Jum 20:30  USD  Unemployment Rate
```

| Bagian | Fungsi |
|---|---|
| **AUTO ON/OFF** | ON: EA memasang dan mengganti pending order otomatis. OFF: EA hanya menghitung level, dan order dipasang lewat tombol manual. |
| **M1 · 00:10** | Timeframe chart dan hitung mundur sampai candle berikutnya |
| **Help** | Menampilkan panduan singkat di samping panel |
| **-** | Minimize atau tampilkan kembali panel (panel utama dan Running Trades masing-masing punya tombolnya sendiri) |
| **% RISK / PIPS / FIXED / TAHAN** | Mode lot (lihat bagian 3) |
| **LAYERS** | Jumlah layer per sisi, dari 1 sampai 20 |
| **Lot / Risk % / $ / Pip** | Nilai dasar lot. Labelnya berubah sesuai mode. |
| **Mult/Layer** | Pengali lot tiap layer. Contoh `1,1,1,2,2,3,3` dengan lot 0.10 menghasilkan 0.10, 0.10, 0.10, 0.20, 0.20, 0.30, 0.30. Jika jumlah angka lebih sedikit dari jumlah layer, angka terakhir dipakai untuk layer sisanya. |
| **Floor / Ceiling** | Terisi otomatis dari zona. Ketik harga untuk mengisi manual (tombol berubah menjadi **M**, warna oranye). Klik **M** untuk kembali ke Auto (**A**). Klik **A** untuk mengunci harga yang sedang tampil sebagai manual. |
| **Entry / Cut Loss / Stoploss / TP** | Dihitung otomatis dan tidak bisa diketik |
| **BUY LIMIT / SELL LIMIT** | Memasang semua layer satu sisi secara manual. Pending lama di sisi itu dihapus lebih dulu. |
| **CLOSE ALL POSITIONS [n]** | Menutup semua posisi EA yang sedang berjalan |
| **SET** | Menampilkan baris pengaturan Entry %, TP %, CL %, SL % |
| **DELETE PENDING ORDERS [n]** | Menghapus semua pending order EA |
| **DELETE PO BUY / SELL [n]** | Menghapus pending order Buy saja atau Sell saja |
| **Unlock Lines** | Garis Ceiling dan Floor di chart bisa digeser dengan mouse. Hasil geseran langsung menjadi harga manual. |
| **Baris PAC** | TF zona, ORI/REA (original/reaction), `piv` = jumlah pivot, `t` = jumlah pantulan / batas, TREND BUY/SELL, lebar area dalam pips, `(1/2)` = mode setengah area, `lotx` = pengali lot area lebar, `TP opp` = TP memakai opposing zone, `jauh` = area jauh dari harga |
| **Running Trades** | Daftar posisi berjalan (arah, lot, harga open, profit/loss) dan totalnya |
| **Events High Impact** | Daftar berita high impact USD dalam waktu WIB, dengan status filter berita (lihat bagian 4a) |

Isian panel disimpan ke file dan dipulihkan saat ganti timeframe atau saat MT5 dibuka ulang. Ada dua cara memakai nilai dari tab Inputs: ubah salah satu parameter input, atau set `InpRestorePanel = false`.

## 3. Mode lot

| Mode | Isi kolom | Rumus lot layer ke-n |
|---|---|---|
| **TAHAN** (default) | Ketahanan pips per layer | `Balance ÷ (pips × nilai 1 pip untuk 1 lot) × Mult[n]`. 5000 pips pada XAUUSD (1 pip = 0.10, nilai $10/lot) = balance ÷ 50.000. Tombol ▲▼ naik/turun 500. |
| **FIXED** | Lot dasar | `Lot × Mult[n]` |
| **PIPS** | Nilai $ per pip | `($/pip ÷ nilai 1 pip untuk 1 lot) × Mult[n]`. Ukuran 1 pip diatur di `InpPipSize` (default 0.10 untuk XAUUSD). |
| **% RISK** | Risiko % balance | Lot dihitung supaya total rugi **semua layer** jika Stoploss (atau CL pada mode `CL_AS_SL`) kena ≈ X% balance, dengan perbandingan sesuai Mult/Layer |

Pada mode TAHAN, FIXED, dan PIPS, lot dikali `InpWideLotFactor` jika area lebih dari `InpAreaWidePips`. Lot dibulatkan ke step lot broker dan dibatasi oleh `InpMaxLot`. Jika hasil hitungan lebih kecil dari lot minimal, panel menampilkan **(min lot!)**.

## 4. Cara kerja AUTO

1. Setiap candle baru (TF pertama di `InpTFList`), EA memindai setiap TF dalam daftar:
   - *Base*: 1 sampai `InpBaseMax` candle kecil (body/range ≤ `InpBaseBodyRatio` atau body ≤ `InpBaseBodyATR` × ATR).
   - *Leg-out*: candle pertama sesudah base kuat (`InpLegBodyATR`, `InpLegBodyRatio`), dan dalam `InpLegMaxBars` candle harga close menjauh ≥ `InpLegOutATR` × ATR.
   - *Leg-in*: gerakan menuju base dalam `InpLegMaxBars` candle sebelumnya (≥ `InpLegInATR` × ATR). Searah leg-out = **original**, berlawanan = **reaction**.
   - Distal sudah tersentuh = gugur. Kunjungan harga ke base yang memantul dihitung sebagai **pivot**.
2. Pemilihan zona: DBD di atas harga (atap) dan RBR di bawah harga (lantai), mulai dari TF terkecil. Pasangan dari TF terkecil yang dekat dengan harga dipakai. Jika hanya satu sisi ada, mode **trending** (satu sisi, TP 1:1). Floor atau Ceiling yang diisi manual selalu didahulukan.
3. Layer dibagi rata dari Entry (proximal) sampai Ceiling/Floor (`InpLayerCoverPct`), lalu dipasang sebagai Sell Limit dan Buy Limit bersamaan.
4. Jika level berubah (zona baru, isian panel diubah, harga manual diganti) dan belum ada posisi, pending lama dihapus dan dipasang ulang.
5. **Selama ada posisi terbuka, level dikunci.** Perubahan baru diterapkan setelah semua posisi selesai.
6. Setelah posisi satu sisi tertutup:
   - **TP biasa**: zona masih hidup, layer dipasang lagi (re-entry) sampai batas pantulan tercapai (`InpReuseZone`).
   - **CL / SL / TP pindah ke proximal** (distal sudah tersentuh): zona ditandai terpakai dan EA mencari zona baru.
   - **Ditutup manual** (CLOSE ALL): sisi itu tidak dipasang lagi sampai level berubah atau tombol BUY/SELL LIMIT ditekan.

## 4a. Filter berita

- Data diambil dari **kalender ekonomi bawaan MT5** dan dimuat ulang setiap 5 menit. Waktu ditampilkan dalam **WIB** (`InpNewsTZHours = 7`, `InpNewsTZLabel = "WIB"`).
- Warna baris berita:
  - **Merah**: sedang dalam jendela berita.
  - **Oranye**: berita kurang dari 2 jam lagi.
  - **Putih**: berita masih lebih dari 2 jam lagi.
- AUTO berhenti dari **30 menit sebelum** sampai **30 menit sesudah** berita (`InpNewsBeforeMin`, `InpNewsAfterMin`). Selama jendela itu:
  - Pending order EA dihapus saat jendela dimulai (`InpNewsDeletePending`).
  - Tidak ada order baru dari AUTO.
  - Posisi yang sudah berjalan tetap dengan TP/SL-nya.
  - Setelah jendela selesai, AUTO memasang lagi layer yang belum terisi.
- Tombol manual BUY/SELL LIMIT tetap bisa dipakai saat berita.
- Pilihan lain:
  - `InpNewsIncludeMedium`: ikutkan berita medium impact.
  - `InpNewsCurrency`: ganti mata uang berita.
  - `InpUseNewsFilter = false`: matikan filter berita.
- **Kalender tidak tersedia di Strategy Tester.** Saat backtest, filter berita tidak aktif dan panel menampilkan keterangan itu.

## 5. Cara memasang

1. Di MT5 buka **File → Open Data Folder → MQL5 → Experts**, lalu salin `SD_RBR_DBD_EA.mq5` ke folder itu.
2. Buka file di **MetaEditor**, lalu tekan **F7 (Compile)**. Pastikan hasilnya 0 error.
3. Pasang EA di chart **XAUUSD M1** dan aktifkan **Algo Trading**. Zona tetap dicari di M1–M5 apa pun TF chart-nya, tetapi hitung mundur candle di panel mengikuti TF chart.
4. Gunakan akun **Hedging**.
5. Jika panel terlalu kecil atau terlalu besar, ubah `InpPanelScale`. Posisi panel diatur dengan `InpPanelX` dan `InpPanelY`.

## 6. Batasan yang perlu diketahui

- **Ambang deteksi adalah perkiraan.** Materi PAC tidak memberi angka pasti untuk "candle base" atau "leg kuat", sehingga nilai default (`InpBaseBodyRatio`, `InpLegBodyATR`, `InpLegOutATR`, `InpLegInATR`, `InpMergeGapATR`) perlu disetel. Bandingkan kotak zona di chart dengan zona yang Anda tandai sendiri.
- "Dekat dengan harga" tidak didefinisikan di materi. Default `InpNearMaxPips = 0` berarti zona dari M1 selalu dianggap dekat. Isi misalnya 150 jika ingin EA naik ke M5 saat area M1 jauh.
- Pantulan dihitung di garis Entry (proximal) pada TF zona, sejak leg-out selesai.
- Daftar zona terpakai disimpan di memori. Setelah EA dimuat ulang, zona yang pernah kena CL bisa dipakai lagi jika masih hidup.
- Filter spread, jam, berita, dan rugi harian hanya berlaku untuk AUTO. Tombol manual selalu dijalankan.
- Jika pending sisi yang sedang punya posisi terhapus karena berita, layer itu tidak dipasang lagi sampai posisinya selesai.
- Setelah tombol DELETE PO ditekan, AUTO tidak memasang ulang sisi itu sampai level berubah atau tombol BUY/SELL LIMIT ditekan.
- Kode belum dikompilasi di MetaEditor (tidak tersedia di lingkungan pembuatan). Tekan F7 dan kirim pesan error jika ada.
- Uji dulu di **Strategy Tester** (mode *Every tick based on real ticks*, aktifkan *Visual mode* untuk melihat panel), lalu di akun demo. Kalender berita tidak tersedia di tester.
