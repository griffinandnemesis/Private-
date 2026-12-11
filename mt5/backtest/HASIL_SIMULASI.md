# Hasil simulasi PAC ZONE EA v3.0 (Python)

- Data: XAUUSDr M1 HFM, 2026.09.01 – 2026.12.11 (100.794 candle, spread 0.14–0.23)
- Model: tiruan "1 minute OHLC" MT5 (4 tick per candle). Tanpa filter berita, swap, komisi.
- Satuan: USD untuk lot 0.01 per layer. Mode TAHAN 5000 pips: lot 0.01 = balance 500 USD,
  jadi kolom % = USD / 500.
- Script: `pac_sim.py` (contoh: `python3 pac_sim.py data.csv --set InpMinRange=20 --set InpTrendSingleSide=false`)

| Setting | Plan | Win | Net USD | Net % | PF | Max DD % |
|---|---|---|---|---|---|---|
| A default | 1361 | 64.8% | -1171 | -234% | 0.89 | 299% |
| A2 trend off | 784 | 60.7% | -773 | -155% | 0.89 | 207% |
| A3 TP shift off | 1244 | 58.6% | -487 | -98% | 0.96 | 259% |
| A4 base maks 1.5 ATR | 1372 | 64.9% | -1186 | -237% | 0.88 | 272% |
| B area >= 50 pips (MinRange 20) + trend off | 454 | 56.8% | -396 | -79% | 0.92 | 127% |
| B2 B + TP shift off | 418 | 51.2% | -42 | -8% | 0.99 | 129% |
| B3 B + base maks 1.5 ATR | 398 | 57.0% | -56 | -11% | 0.99 | 99% |
| B4 B + area 50–70 pips | 203 | 60.1% | -484 | -97% | 0.79 | 117% |
| B5 B + pivot wajib | 174 | 50.6% | -409 | -82% | 0.78 | 94% |
| B6 B + 3 layer | 414 | 51.2% | +6 | +1% | 1.00 | 76% |
| C B + TF M3,M5 | 162 | 60.5% | -274 | -55% | 0.86 | 110% |
| D C + TP shift off | 158 | 48.7% | -548 | -110% | 0.79 | 166% |
| C2 C + base maks 1.5 ATR | 111 | 52.3% | -479 | -96% | 0.69 | 114% |
| C3 B + M5 saja | 63 | 63.5% | -33 | -7% | 0.95 | 42% |
| C4 C + CL sentuh | 164 | 50.0% | -1018 | -204% | 0.58 | 214% |
| C5 C + CL = SL broker | 164 | 50.6% | -508 | -102% | 0.74 | 119% |
| E1 B + CL 15% | 441 | 62.8% | -829 | -166% | 0.85 | 199% |
| E2 B + CL 30% | 408 | 70.6% | -1184 | -237% | 0.81 | 271% |
| E3 B + tanpa CL (SL saja) | 406 | 70.7% | -1257 | -251% | 0.80 | 285% |
| E4 B + TP 40% | 492 | 60.4% | -412 | -82% | 0.91 | 133% |
| E5 B + sentuhan maks 1 | 363 | 55.9% | -5 | -1% | 1.00 | 79% |
| E6 B + sentuhan maks 2 | 423 | 56.5% | -178 | -36% | 0.96 | 100% |
| E7 B + zona reaction | 850 | 55.3% | -2357 | -471% | 0.78 | 483% |
| E8 B + 1 layer | 345 | 57.1% | -173 | -35% | 0.89 | 59% |
| E9 B + sebaran layer 80% | 486 | 60.9% | -595 | -119% | 0.88 | 200% |
| E10 B + tanpa re-entry | 367 | 55.0% | -236 | -47% | 0.94 | 93% |
| E11 B + umur zona tanpa batas | 428 | 53.7% | -529 | -106% | 0.88 | 149% |
| E12 B + near 150 pips | 454 | 57.0% | -337 | -67% | 0.93 | 127% |

Setting A (default): plan dengan layer terisi sebagian +5951 USD, plan dengan semua 5 layer terisi -7123 USD.
Kalibrasi (A dengan `InpWideLotFactor=1`, sebanding dengan MT5 FIXED 0.01 lot): -1421 USD.

## Putaran 2: pivot ZigZag (setting EA asli iScalp Pro)

Opsi baru simulator (belum ada di EA):
- `InpPivotMode=1`: pivot = titik ZigZag (Depth 5, Deviation 2, Backstep 2), harus menyentuh base tanpa menembus distal.
- `InpPickLastPivot`: pilih zona yang disentuh pivot terakhir.
- `InpLegMaxBars=6` + `InpZoneLegWick=true`: leg-out boleh sampai 6 candle, dan wick candle leg-out pertama ikut masuk zona.
  Dengan ini zona 11 Des 17:24–17:25 (3691.38–3698.01) cocok persis dengan zona EA asli.
- `InpSLRiskMult`: SL = Entry + X × (CL − Entry). EA asli memakai 3.0 dengan CL buffer 20% area (`InpCLPct=5`).

N7 = `InpPivotMode=1 InpRequirePivot=true InpLegMaxBars=6 InpZoneLegWick=true InpMinRange=20 InpTrendSingleSide=false InpMaxTouches=1`

| Setting | Plan | Win | Net % | PF | Max DD % |
|---|---|---|---|---|---|
| N1 deteksi baru (pivot ZZ wajib) | 1050 | 62.5% | -173% | 0.90 | 225% |
| N4 N1 + area >= 50 pips + trend off | 317 | 57.7% | -27% | 0.96 | 99% |
| **N7 N4 + sentuhan maks 1** | 199 | 58.3% | **+98%** | 1.31 | 34% |
| N7 + MinRange 15 / 25 / 30 | 236 / 168 / 149 | 59–62% | +105% / +85% / +144% | 1.30 / 1.32 / 1.72 | 28–37% |
| N7 + LegMax 5 / 8 | 166 / 235 | 59.6% | +105% / +93% | 1.43 / 1.25 | 26% / 29% |
| N7 + tanpa re-entry | 187 | 59.4% | +128% | 1.47 | 24% |
| N7 + TP shift off | 186 | 46.8% | +81% | 1.21 | 55% |
| N7 + trend on | 235 | 59.1% | +96% | 1.24 | 42% |
| N7 + CL/SL EA asli | 209 | 52.6% | +42% | 1.13 | 57% |
| N7 + M3,M5 | 58 | 58.6% | +10% | 1.08 | 23% |
| N7 + ZigZag 12/5/3 | 87 | 51.7% | -17% | 0.91 | 81% |
| N7 + pivot tidak wajib | 544 | 55.9% | -84% | 0.92 | 196% |
| N7 + pivot lama (bukan ZZ) | 252 | 56.0% | +37% | 1.08 | 92% |

Per bulan (N7): Sep +377 USD, Okt +121, Nov +44, Des (s/d 11) -51.
Sebagian besar untung dari September. Perlu diuji di data lain (out-of-sample) sebelum dipakai.
