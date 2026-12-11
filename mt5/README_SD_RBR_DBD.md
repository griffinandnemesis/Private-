# SD RBR/DBD EA (MetaTrader 5)

EA Supply & Demand untuk MT5, dibuat untuk **XAUUSD M1**.

- **Base dari Drop-Base-Drop (DBD)** menjadi zona **Sell**. High tertinggi base (wick ikut dihitung) menjadi **Ceiling**.
- **Base dari Rally-Base-Rally (RBR)** menjadi zona **Buy**. Low terendah base (wick ikut dihitung) menjadi **Floor**.
- EA memasang **Sell Limit dan Buy Limit berlapis secara bersamaan**. Setiap order langsung membawa **TP** (garis tengah) dan **SL** (garis CL).

## 1. Rumus level

`Range = Ceiling − Floor`

| Level | Rumus (default) | Input |
|---|---|---|
| CL Sell (SL) | Ceiling + 7.5% × Range | `InpCLPct`, `InpSLExtra` |
| Ceiling | High tertinggi base DBD | – |
| Area Sell | Ceiling − 25% × Range | `InpEntryZonePct` |
| TP | Floor + 50% × Range | `InpTPPct` |
| Area Buy | Floor + 25% × Range | `InpEntryZonePct` |
| Floor | Low terendah base RBR | – |
| CL Buy (SL) | Floor − 7.5% × Range | `InpCLPct`, `InpSLExtra` |

Contoh dari gambar referensi: Ceiling 3664.670, Floor 3651.221, Range 13.449.
Hasilnya Area Sell 3661.308, TP 3657.946, Area Buy 3654.583, CL 3665.679. Semuanya sama dengan gambar.

## 2. Cara memasang

1. Di MT5 buka **File → Open Data Folder → MQL5 → Experts**.
2. Salin `SD_RBR_DBD_EA.mq5` ke folder tersebut.
3. Buka file di **MetaEditor**, lalu tekan **F7 (Compile)**. Pastikan hasilnya 0 error.
4. Pasang EA di chart **XAUUSD M1**, lalu aktifkan **Algo Trading**.
5. Gunakan akun **Hedging**, karena Buy dan Sell bisa terbuka bersamaan.

## 3. Cara kerja EA

1. **Deteksi pola** (setiap candle baru di `InpTF`):
   - *Leg*: candle dengan body ≥ `InpLegBodyATR` × ATR dan body/range ≥ `InpLegBodyRatio`.
   - *Base*: 1 sampai `InpBaseMax` candle kecil (body/range ≤ `InpBaseBodyRatio` atau body ≤ `InpBaseBodyATR` × ATR).
   - RBR = leg naik → base → leg naik. DBD = leg turun → base → leg turun.
   - Zona dibuang jika sudah ditembus. Jika `InpRequireFresh` aktif, zona yang sudah pernah disentuh juga dibuang.
2. **Pasangan zona**: zona DBD di atas harga dan zona RBR di bawah harga, dipilih yang terbaru atau yang terdekat (`InpZonePick`).
3. **Pasang order**: layer dibagi rata dari Area Sell sampai Ceiling (dan dari Area Buy sampai Floor). Lebar sebaran diatur dengan `InpLayerCoverPct`.
   - Layer 1 adalah yang paling dekat ke harga. Layer terakhir paling dekat ke Ceiling/Floor.
   - Lot layer ke-n = `lot awal × InpLotMultiplier^(n−1) + InpLotAdd × (n−1)`.
4. **Exit**: setiap order sudah membawa TP dan SL dari broker.
   - Setelah posisi satu sisi tertutup, pending sisi itu dihapus dan zonanya ditandai terpakai.
   - Jika yang kena adalah CL dan `InpCancelAllOnSL` aktif, semua pending dihapus. EA lalu mencari pasangan zona baru.
5. **Selama ada posisi terbuka**, setup dikunci: zona dan level tidak berubah sampai posisi selesai.
6. **Selama belum ada posisi**, jika muncul zona yang lebih baru atau lebih dekat (`InpUpdateBetterZone`), pending lama dihapus dan diganti sesuai zona baru.

## 4. Contoh setting

| Gaya | Layer | Mode lot | Multiplier | Keterangan |
|---|---|---|---|---|
| Flat | 4 | Lot tetap 0.01 | 1.0 | Semua layer 0.01 |
| Martingale lembut | 4 | Lot tetap 0.01 | 1.5 | 0.01 / 0.01 / 0.02 / 0.03 (setelah dibulatkan ke step lot) |
| Berbasis risiko | 4 | Risiko 2% | 1.3 | Total rugi semua layer jika CL kena ≈ 2% balance |

**Catatan mode risiko:** jika hasil hitungan lebih kecil dari lot minimal broker, EA memakai lot minimal. Risiko nyata lalu lebih besar dari setting, dan panel menampilkan peringatan.

## 5. Input penting untuk XAUUSD M1

- `InpMinRange` (default 3.0): range Ceiling−Floor minimal dalam harga. Range yang terlalu kecil membuat spread memakan profit.
- `InpMaxSpread` (default 0.40): order baru tidak dipasang jika spread lebih besar dari nilai ini. Satuan semua input jarak adalah **harga**, bukan points.
- `InpMinTPDistance` (default 1.0): jarak minimal layer 1 ke TP.
- `InpUseTimeFilter`: hindari jam rollover dan rilis berita.
- `InpMaxDailyLossPct`: batas rugi harian.

## 6. Batasan yang perlu diketahui

- Daftar zona terpakai disimpan di memori. Jika EA di-restart saat ada posisi terbuka, posisi tetap aman karena TP/SL sudah ada di broker. EA baru membuat setup baru setelah posisi itu selesai.
- Deteksi memakai candle leg tunggal. Leg yang terdiri dari beberapa candle kecil tidak terdeteksi sebagai leg.
- Uji dulu di **Strategy Tester** (mode *Every tick based on real ticks*), lalu di akun demo, sebelum dipakai di akun real.
