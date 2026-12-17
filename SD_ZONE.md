# S&D Zone — Indikator Supply & Demand (konsep mirip iZone)

File: `sd_zone_indicator.pine` (Pine Script v5, TradingView)

Indikator ini dibuat ulang dari **prinsip kerja** indikator iZone yang terlihat di video Nusantara FX. Kode asli iZone tertutup, jadi ini bukan salinan. Ini versi terbuka yang logikanya bisa Anda lihat dan ubah sendiri. Hasil zonanya bisa sedikit berbeda dari iZone.

## 1. Cara memasang

1. Di TradingView, buka **Pine Editor** di bagian bawah layar.
2. Hapus kode bawaan, lalu tempel seluruh isi `sd_zone_indicator.pine`.
3. Klik **Save**, lalu **Add to chart**.
4. Cocok untuk TF 15m sampai 4h. Di video, TF yang dipakai adalah 1h.

## 2. Cara membaca chart

Contoh label: `SZ #1 P: 0.63340 D: 0.63566`

| Bagian | Arti |
|---|---|
| `SZ` / `DZ` | Supply Zone (merah, area jual) atau Demand Zone (hijau, area beli) |
| `#1, #2, …` | Urutan zona dari yang paling dekat dengan harga sekarang |
| `P` (Proximal) | Batas zona yang terdekat ke harga, yaitu area entry |
| `D` (Distal) | Batas terjauh. Pasang Stop Loss sedikit di luar garis ini |
| `(Pv)` + garis putus-putus | Zona dari swing high/low (Pivot Zone) |
| `*` + warna lebih pudar | **Not Fresh**: zona sudah pernah disentuh harga |
| Garis hijau | Reference Line, yaitu harga Open dari timeframe besar (default harian) |

## 3. Prinsip kerja (langkah demi langkah)

1. **Klasifikasi candle** memakai `Calibration`:
   - Body ≤ Calibration × range: candle **BASE** (kecil, harga ragu-ragu).
   - Body > Calibration × range, dan range ≥ `Min. range impuls` × ATR(14): candle **IMPULS** (leg-out).
2. **Pola Base → Impuls**: saat candle impuls close, indikator melihat ke belakang 1 sampai `Maks. jumlah candle base` candle base berturut-turut.
   - Impuls turun (Rally-Base-Drop / Drop-Base-Drop) menghasilkan **Supply Zone**.
   - Impuls naik (Drop-Base-Rally / Rally-Base-Rally) menghasilkan **Demand Zone**.
   - Jika opsi "Leg-out harus close melewati base" aktif, candle impuls wajib close di luar range base. Tujuannya membuang impuls yang lemah.
3. **Garis zona**:
   - *Body to Wick* (default): Proximal di body base yang paling dekat ke harga, Distal di ujung wick terjauh (termasuk wick leg-out).
   - *Wick to Wick*: Proximal di ujung wick base, jadi zona lebih tebal.
4. **Pivot Zone**: swing high atau swing low (panjang kiri/kanan = `Panjang pivot`) juga dijadikan zona, dari body ke ujung wick. Bisa disembunyikan dengan `Hide Pivot Zone`.
5. **Filter Daily ATR**: zona yang tebalnya (P ke D) melebihi `Maximum Area by Daily ATR (%)` × ATR harian dibuang, karena SL-nya akan terlalu lebar.
6. **Fresh / Not Fresh / Hapus**:
   - Zona baru berstatus **Fresh**.
   - Saat harga menyentuh Proximal, status berubah menjadi **Not Fresh** dan alert dikirim.
   - Saat harga menembus Distal (dengan close atau wick, sesuai setting), zona **dihapus**.
7. **Penomoran**: zona supply dan demand yang masih aktif diurutkan berdasarkan jarak ke harga. Hanya `Jumlah zona per sisi` terdekat yang digambar.
8. **Non-repaint**: zona hanya dibuat atau diubah saat candle **close**. ATR harian diambil dari hari yang sudah selesai, dan Reference Line memakai harga Open yang sudah diketahui sejak awal periode.

## 4. Pengaturan

| Input | Default | Efek |
|---|---|---|
| Calibration | 0.5 | Lebih kecil = syarat base lebih ketat, zona lebih sedikit tapi lebih bersih |
| Maks. jumlah candle base | 3 | Jumlah candle base maksimal dalam satu zona |
| Min. range impuls (× ATR) | 1.0 | Naikkan ke 1.5–2 untuk hanya mengambil impuls yang kuat |
| Leg-out harus close melewati base | On | Filter impuls lemah |
| Cara gambar zona | Body to Wick | Wick to Wick menghasilkan zona lebih tebal |
| Hide Pivot Zone | Off | On = hanya zona base-impuls |
| Zona batal jika Distal ditembus oleh | Close | Wick = lebih ketat |
| Enable Filter Daily ATR / Maximum Area (%) | On / 100 | Batas tebal zona terhadap ATR harian |
| Common Timeframe | 1 day | Timeframe untuk Reference Line |
| Jumlah zona per sisi | 5 | SZ #1–#5 dan DZ #1–#5, sama seperti di video |

## 5. Cara memakai untuk trading (konsep umum)

- **Sell**: limit atau konfirmasi di **P** Supply Zone, SL beberapa pip di atas **D**, target di Demand Zone terdekat.
- **Buy**: limit atau konfirmasi di **P** Demand Zone, SL beberapa pip di bawah **D**, target di Supply Zone terdekat.
- Utamakan zona yang **Fresh**, tipis, dan searah dengan posisi harga terhadap Reference Line:
  - Harga di atas Open harian: utamakan buy di demand.
  - Harga di bawah Open harian: utamakan sell di supply.
- Pastikan rasio reward:risk minimal 1:2 sebelum entry.

## 6. Alert

Buat alert dengan kondisi **S&D Zone → Any alert() function call**. Alert akan muncul saat harga pertama kali menyentuh zona yang masih Fresh.

## ⚠️ Catatan

Zona Supply & Demand adalah **area peluang, bukan jaminan** harga akan berbalik. Uji dulu di akun demo atau dengan *Bar Replay*, lalu sesuaikan Calibration dan filter dengan pair dan timeframe yang Anda pakai.
