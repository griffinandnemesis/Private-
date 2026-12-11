# SD RBR/DBD EA v2.2 (MetaTrader 5) + Panel Kontrol

EA Supply & Demand untuk MT5, dibuat untuk **XAUUSD M1**.

- **Base dari Drop-Base-Drop (DBD)** menjadi zona **Sell**. High tertinggi base (wick ikut dihitung) menjadi **Ceiling**.
- **Base dari Rally-Base-Rally (RBR)** menjadi zona **Buy**. Low terendah base (wick ikut dihitung) menjadi **Floor**.
- Sell Limit dan Buy Limit berlapis dipasang **otomatis** (AUTO ON) atau **manual** lewat tombol di panel. Setiap order langsung membawa TP dan SL.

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
[● AUTO ON]  SD ZONE EA          M1 · 00:10  [Help] [-]
[% RISK][PIPS][FIXED]   LAYERS : [▼][  7  ][▲]
Lot      [▼][ 0.10 ][▲]   0.10 ~ 0.30 lot / layer
Mult/Layer : [1,1,1,2,2,3,3]   Total: 1.30 lot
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
[✓] Unlock Lines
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
| **% RISK / PIPS / FIXED** | Mode lot (lihat bagian 3) |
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
| **Running Trades** | Daftar posisi berjalan (arah, lot, harga open, profit/loss) dan totalnya |
| **Events High Impact** | Daftar berita high impact USD dalam waktu WIB, dengan status filter berita (lihat bagian 4a) |

Isian panel disimpan ke file dan dipulihkan saat ganti timeframe atau saat MT5 dibuka ulang. Ada dua cara memakai nilai dari tab Inputs: ubah salah satu parameter input, atau set `InpRestorePanel = false`.

## 3. Mode lot

| Mode | Isi kolom | Rumus lot layer ke-n |
|---|---|---|
| **FIXED** | Lot dasar | `Lot × Mult[n]` |
| **PIPS** | Nilai $ per pip | `($/pip ÷ nilai 1 pip untuk 1 lot) × Mult[n]`. Ukuran 1 pip diatur di `InpPipSize` (default 0.10 untuk XAUUSD). |
| **% RISK** | Risiko % balance | Lot dihitung supaya total rugi **semua layer** jika Stoploss (atau CL pada mode `CL_AS_SL`) kena ≈ X% balance, dengan perbandingan sesuai Mult/Layer |

Lot dibulatkan ke step lot broker dan dibatasi oleh `InpMaxLot`. Jika hasil hitungan lebih kecil dari lot minimal, panel menampilkan **(min lot!)**.

## 4. Cara kerja AUTO

1. Setiap candle baru di `InpTF`, EA mencari pola:
   - *Leg*: candle dengan body ≥ `InpLegBodyATR` × ATR dan body/range ≥ `InpLegBodyRatio`.
   - *Base*: 1 sampai `InpBaseMax` candle kecil.
   - Zona dibuang jika sudah ditembus. Jika `InpRequireFresh` aktif, zona yang sudah pernah disentuh juga dibuang.
2. EA mengambil zona DBD di atas harga dan zona RBR di bawah harga. Floor atau Ceiling yang diisi manual selalu didahulukan.
3. Layer dibagi rata dari Entry sampai Ceiling/Floor (`InpLayerCoverPct`), lalu dipasang sebagai Sell Limit dan Buy Limit bersamaan.
4. Jika level berubah karena zona baru, isian panel diubah, atau harga manual diganti, dan belum ada posisi terbuka, pending lama dihapus dan dipasang ulang sesuai level baru.
5. **Selama ada posisi terbuka, level dikunci.** Perubahan di panel baru diterapkan setelah semua posisi selesai.
6. Setelah posisi satu sisi tertutup (TP, CL, SL, atau manual), sisi itu tidak dipasang lagi:
   - Jika levelnya auto, zona ditandai terpakai dan EA mencari zona baru.
   - Jika levelnya manual, ganti harga Floor/Ceiling atau tekan tombol BUY/SELL LIMIT untuk memasang lagi.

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
3. Pasang EA di chart **XAUUSD M1** dan aktifkan **Algo Trading**.
4. Gunakan akun **Hedging**.
5. Jika panel terlalu kecil atau terlalu besar, ubah `InpPanelScale`. Posisi panel diatur dengan `InpPanelX` dan `InpPanelY`.

## 6. Batasan yang perlu diketahui

- Daftar zona terpakai disimpan di memori. Setelah EA dimuat ulang, layer yang pernah terisi lalu tertutup bisa dipasang lagi jika levelnya masih sama.
- Deteksi memakai candle leg tunggal. Leg yang terdiri dari beberapa candle kecil tidak terdeteksi sebagai leg.
- Filter spread, jam, berita, dan rugi harian hanya berlaku untuk AUTO. Tombol manual selalu dijalankan.
- Jika pending sisi yang sedang punya posisi terhapus karena berita, layer itu tidak dipasang lagi sampai posisinya selesai.
- Setelah tombol DELETE PO ditekan, AUTO tidak memasang ulang sisi itu sampai level berubah atau tombol BUY/SELL LIMIT ditekan.
- Uji dulu di **Strategy Tester** (mode *Every tick based on real ticks*, aktifkan *Visual mode* untuk melihat panel), lalu di akun demo.
