//+------------------------------------------------------------------+
//|                                               SD_RBR_DBD_EA.mq5  |
//|  EA Supply & Demand:                                             |
//|   - Base dari Drop-Base-Drop (DBD) = zona SELL  -> Ceiling        |
//|   - Base dari Rally-Base-Rally (RBR) = zona BUY  -> Floor         |
//|   - Area entry  = X% (default 25%) dari Ceiling / Floor           |
//|   - TP          = garis tengah (default 50%)                      |
//|   - CL (SL)     = X% (default 7.5%) di luar Ceiling / Floor       |
//|   Buy Limit & Sell Limit berlapis (flat / martingale) dipasang    |
//|   bersamaan, lengkap dengan TP & SL.                              |
//+------------------------------------------------------------------+
#property copyright   "SD Zone EA"
#property version     "1.00"
#property description "Deteksi zona RBR (demand/Buy) dan DBD (supply/Sell)."
#property description "Pasang Buy Limit & Sell Limit berlapis di area entry, TP di garis tengah, SL di garis CL."

#include <Trade/Trade.mqh>

//+------------------------------------------------------------------+
//| Enum                                                             |
//+------------------------------------------------------------------+
enum ENUM_LOT_MODE
  {
   LOT_FIXED        = 0, // Lot tetap (layer 1)
   LOT_RISK_PERCENT = 1  // Risiko % balance (total semua layer per sisi)
  };

enum ENUM_ZONE_PICK
  {
   PICK_MOST_RECENT = 0, // Zona terbaru
   PICK_NEAREST     = 1  // Zona terdekat dari harga
  };

//+------------------------------------------------------------------+
//| Input                                                            |
//+------------------------------------------------------------------+
input group "=== Umum ==="
input long            InpMagic            = 250611;       // Magic number
input string          InpComment          = "SDZ";        // Prefix komentar order
input ENUM_TIMEFRAMES InpTF               = PERIOD_M1;    // Timeframe deteksi zona

input group "=== Deteksi Pola RBR / DBD ==="
input int             InpLookback         = 300;          // Jumlah bar yang dipindai
input int             InpATRPeriod        = 14;           // Periode ATR
input double          InpLegBodyATR       = 1.0;          // Leg: body minimal (x ATR)
input double          InpLegBodyRatio     = 0.55;         // Leg: body/range candle minimal (0-1)
input int             InpBaseMin          = 1;            // Base: jumlah candle minimal
input int             InpBaseMax          = 5;            // Base: jumlah candle maksimal
input double          InpBaseBodyRatio    = 0.5;          // Base: body/range candle maksimal (0-1)
input double          InpBaseBodyATR      = 0.5;          // Base: body maksimal (x ATR)
input double          InpBaseMaxHeightATR = 0.0;          // Base: tinggi zona maksimal (x ATR, 0 = off)
input bool            InpRequireBreakout  = true;         // Leg-out harus close di luar base
input bool            InpAllowReversal    = false;        // Ikutkan DBR (demand) & RBD (supply)
input bool            InpRequireFresh     = true;         // Zona baru harus fresh (belum disentuh)
input int             InpMaxZoneAgeBars   = 0;            // Umur zona maksimal (bar, 0 = tanpa batas)
input ENUM_ZONE_PICK  InpZonePick         = PICK_MOST_RECENT; // Cara memilih zona
input bool            InpUpdateBetterZone = true;         // Ganti zona jika ada yang lebih baru/dekat (tanpa posisi)

input group "=== Level (% dari Range Ceiling - Floor) ==="
input double          InpEntryZonePct     = 25.0;         // Kedalaman area entry dari Ceiling/Floor (%)
input double          InpTPPct            = 50.0;         // Posisi garis TP dari Floor (%)
input double          InpCLPct            = 7.5;          // Cut Loss di luar Ceiling/Floor (%)
input double          InpSLExtra          = 0.0;          // Tambahan jarak SL (harga, mis. 0.20)
input double          InpMinRange         = 3.0;          // Range minimal Ceiling-Floor (harga)
input double          InpMaxRange         = 0.0;          // Range maksimal (harga, 0 = tanpa batas)
input double          InpMinTPDistance    = 1.0;          // Jarak minimal layer 1 ke TP (harga)

input group "=== Layer & Lot ==="
input bool            InpTradeSell        = true;         // Aktifkan Sell Limit (zona DBD)
input bool            InpTradeBuy         = true;         // Aktifkan Buy Limit (zona RBR)
input int             InpLayers           = 4;            // Jumlah layer per sisi (1-20)
input double          InpLayerCoverPct    = 100.0;        // Sebaran layer di area entry (% , 100 = sampai Ceiling/Floor)
input ENUM_LOT_MODE   InpLotMode          = LOT_FIXED;    // Mode lot
input double          InpFixedLot         = 0.01;         // Lot layer 1 (mode Lot tetap)
input double          InpRiskPercent      = 2.0;          // Risiko total per sisi jika CL kena (% balance)
input double          InpLotMultiplier    = 1.0;          // Pengali lot per layer (1.0 = flat, >1 = martingale)
input double          InpLotAdd           = 0.0;          // Tambahan lot per layer (aditif)
input double          InpMaxLot           = 1.0;          // Lot maksimal per order

input group "=== Manajemen Order ==="
input bool            InpDeleteSideOnClose = true;        // Hapus pending sisi yang sama setelah posisinya tertutup
input bool            InpCancelAllOnSL     = true;        // Jika CL kena, hapus semua pending (dua sisi)
input int             InpPendingExpiryMin  = 0;           // Kedaluwarsa pending (menit, 0 = tidak)
input int             InpDeviationPoints   = 50;          // Deviasi harga (points)

input group "=== Filter ==="
input double          InpMaxSpread         = 0.40;        // Spread maksimal saat memasang order (harga, 0 = off)
input bool            InpUseTimeFilter     = false;       // Gunakan filter jam (waktu server)
input int             InpStartHour         = 1;           // Jam mulai (0-23)
input int             InpEndHour           = 22;          // Jam selesai (0-23)
input bool            InpDeleteOutsideHours = true;       // Hapus pending di luar jam trading
input double          InpMaxDailyLossPct   = 0.0;         // Batas rugi harian (% equity, 0 = off)
input bool            InpCloseOnDailyLoss  = false;       // Tutup semua posisi jika batas rugi harian kena

input group "=== Tampilan ==="
input bool            InpDraw              = true;        // Gambar zona & garis di chart
input bool            InpShowPanel         = true;        // Tampilkan panel info
input color           InpSupplyColor       = C'255,205,210'; // Warna zona DBD (Sell)
input color           InpDemandColor       = C'200,235,225'; // Warna zona RBR (Buy)
input color           InpCeilingColor      = clrHotPink;  // Warna Ceiling
input color           InpAreaSellColor     = clrCrimson;  // Warna Area Sell
input color           InpTPColor           = clrSlateBlue;// Warna TP
input color           InpAreaBuyColor      = clrTeal;     // Warna Area Buy
input color           InpFloorColor        = clrGreen;    // Warna Floor
input color           InpCLColor           = clrFireBrick;// Warna CL
input color           InpLayerColor        = clrSilver;   // Warna garis layer

//+------------------------------------------------------------------+
//| Struktur & variabel global                                       |
//+------------------------------------------------------------------+
struct SZone
  {
   bool     valid;
   int      dir;      // -1 = supply (DBD), +1 = demand (RBR)
   datetime tStart;   // waktu candle base pertama (tertua)
   datetime tForm;    // waktu candle leg-out (dipakai sebagai ID zona)
   double   hi;       // high tertinggi base (wick ikut dihitung)
   double   lo;       // low terendah base (wick ikut dihitung)
  };

#define OBJ_PFX    "SDZ_"
#define MAX_LAYERS 20

CTrade   trade;
int      g_atrHandle   = INVALID_HANDLE;
int      g_layers      = 1;
datetime g_lastBarTime = 0;
bool     g_newBar      = false;
bool     g_forceDetect = true;
datetime g_nextTry     = 0;

SZone    g_candSup, g_candDem;       // kandidat hasil deteksi terakhir
SZone    g_sup, g_dem;               // zona setup yang sedang dipakai
bool     g_setup = false;

double   g_ceiling = 0, g_floor = 0, g_range = 0;
double   g_areaSell = 0, g_areaBuy = 0, g_tp = 0, g_slSell = 0, g_slBuy = 0;
double   g_sellPx[], g_buyPx[], g_sellLot[], g_buyLot[];
bool     g_sellPlaced[], g_buyPlaced[];
bool     g_lotWarn = false;

datetime g_usedSup[], g_usedDem[];   // zona yang sudah dipakai (tidak dientri lagi)

bool     g_evtSell = false, g_evtBuy = false;
bool     g_evtSellSL = false, g_evtBuySL = false;

int      g_dayOfYear = -1;
double   g_dayStartBal = 0;
bool     g_dailyBlocked = false;
string   g_status = "";

//+------------------------------------------------------------------+
//| Helper umum                                                      |
//+------------------------------------------------------------------+
void ZoneReset(SZone &z)
  {
   z.valid  = false;
   z.dir    = 0;
   z.tStart = 0;
   z.tForm  = 0;
   z.hi     = 0;
   z.lo     = 0;
  }

string P(const double v) { return DoubleToString(v, _Digits); }

double NormPrice(const double p)
  {
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0)
      ts = _Point;
   return NormalizeDouble(MathRound(p / ts) * ts, _Digits);
  }

double NormLot(double lot)
  {
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(InpMaxLot > 0)
      vmax = MathMin(vmax, InpMaxLot);
   if(step <= 0)
      step = 0.01;
   lot = MathFloor(lot / step + 1e-9) * step;
   if(lot < vmin)
      lot = vmin;
   if(lot > vmax)
      lot = vmax;
   int digits = (step < 1.0) ? (int)MathCeil(-MathLog10(step) - 1e-9) : 0;
   return NormalizeDouble(lot, digits);
  }

string LayerComment(const int side, const int layer)
  {
   return StringFormat("%s %s%d", InpComment, (side < 0 ? "S" : "B"), layer + 1);
  }

void ResetPlaced()
  {
   ArrayInitialize(g_sellPlaced, false);
   ArrayInitialize(g_buyPlaced, false);
  }

//+------------------------------------------------------------------+
//| Klasifikasi candle                                               |
//+------------------------------------------------------------------+
bool IsLeg(const MqlRates &r, const double atr, const int dir)
  {
   double rng = r.high - r.low;
   if(rng <= 0 || atr <= 0)
      return false;
   if(dir > 0 && r.close <= r.open)
      return false;
   if(dir < 0 && r.close >= r.open)
      return false;
   double body = MathAbs(r.close - r.open);
   return (body >= InpLegBodyATR * atr && body / rng >= InpLegBodyRatio);
  }

bool IsBase(const MqlRates &r, const double atr)
  {
   if(atr <= 0)
      return false;
   double rng  = r.high - r.low;
   double body = MathAbs(r.close - r.open);
   if(rng <= 0)
      return true;   // candle datar
   return (body / rng <= InpBaseBodyRatio || body <= InpBaseBodyATR * atr);
  }

//+------------------------------------------------------------------+
//| Zona terpakai                                                    |
//+------------------------------------------------------------------+
bool IsUsed(const int dir, const datetime t)
  {
   if(dir < 0)
     {
      for(int i = 0; i < ArraySize(g_usedSup); i++)
         if(g_usedSup[i] == t)
            return true;
     }
   else
     {
      for(int i = 0; i < ArraySize(g_usedDem); i++)
         if(g_usedDem[i] == t)
            return true;
     }
   return false;
  }

void MarkUsed(const SZone &z)
  {
   if(!z.valid || IsUsed(z.dir, z.tForm))
      return;
   if(z.dir < 0)
     {
      int n = ArraySize(g_usedSup);
      ArrayResize(g_usedSup, n + 1);
      g_usedSup[n] = z.tForm;
     }
   else
     {
      int n = ArraySize(g_usedDem);
      ArrayResize(g_usedDem, n + 1);
      g_usedDem[n] = z.tForm;
     }
  }

//+------------------------------------------------------------------+
//| Jarak zona ke harga (untuk mode "terdekat")                      |
//+------------------------------------------------------------------+
double ZoneDistance(const SZone &z)
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   return (z.dir < 0) ? (z.hi - bid) : (ask - z.lo);
  }

bool IsBetter(const SZone &cand, const SZone &cur)
  {
   if(!cand.valid)
      return false;
   if(!cur.valid)
      return true;
   if(InpZonePick == PICK_NEAREST)
      return ZoneDistance(cand) < ZoneDistance(cur);
   return cand.tForm > cur.tForm;
  }

//+------------------------------------------------------------------+
//| Deteksi zona RBR / DBD                                           |
//+------------------------------------------------------------------+
bool DetectZones(SZone &sup, SZone &dem)
  {
   ZoneReset(sup);
   ZoneReset(dem);

   int need = InpLookback + InpBaseMax + 3;
   MqlRates r[];
   double   atr[];
   ArraySetAsSeries(r, true);
   ArraySetAsSeries(atr, true);

   int n = CopyRates(_Symbol, InpTF, 0, need, r);
   if(n < InpBaseMax + 5)
      return false;
   if(BarsCalculated(g_atrHandle) < n)
      return false;
   if(CopyBuffer(g_atrHandle, 0, 0, n, atr) < n)
      return false;

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   for(int o = 1; o <= InpLookback && o + 2 < n; o++)
     {
      //--- candle leg-out
      int outDir = 0;
      if(IsLeg(r[o], atr[o], +1))
         outDir = +1;
      else
         if(IsLeg(r[o], atr[o], -1))
            outDir = -1;
         else
            continue;

      //--- candle base
      int nb = 0;
      while(nb < InpBaseMax && o + 1 + nb < n && IsBase(r[o + 1 + nb], atr[o + 1 + nb]))
         nb++;
      if(nb < InpBaseMin)
         continue;

      //--- candle leg-in
      int li = o + nb + 1;
      if(li >= n)
         continue;
      int inDir = 0;
      if(IsLeg(r[li], atr[li], +1))
         inDir = +1;
      else
         if(IsLeg(r[li], atr[li], -1))
            inDir = -1;
         else
            continue;

      int ztype = 0;
      if(inDir == +1 && outDir == +1)
         ztype = +1;                                   // RBR -> demand
      else
         if(inDir == -1 && outDir == -1)
            ztype = -1;                                // DBD -> supply
         else
            if(InpAllowReversal && inDir == -1 && outDir == +1)
               ztype = +1;                             // DBR -> demand
            else
               if(InpAllowReversal && inDir == +1 && outDir == -1)
                  ztype = -1;                          // RBD -> supply
               else
                  continue;

      if(InpZonePick == PICK_MOST_RECENT)
        {
         if(ztype < 0 && sup.valid)
            continue;
         if(ztype > 0 && dem.valid)
            continue;
        }

      if(InpMaxZoneAgeBars > 0 && o > InpMaxZoneAgeBars)
         continue;

      //--- batas base (wick ikut dihitung)
      double hi = r[o + 1].high, lo = r[o + 1].low;
      for(int k = o + 1; k <= o + nb; k++)
        {
         hi = MathMax(hi, r[k].high);
         lo = MathMin(lo, r[k].low);
        }
      if(InpBaseMaxHeightATR > 0 && (hi - lo) > InpBaseMaxHeightATR * atr[o + 1])
         continue;

      if(InpRequireBreakout)
        {
         if(ztype > 0 && r[o].close <= hi)
            continue;
         if(ztype < 0 && r[o].close >= lo)
            continue;
        }

      //--- cek apakah zona sudah ditembus / disentuh setelah terbentuk
      bool broken = false, touched = false;
      for(int j = o - 1; j >= 0; j--)
        {
         if(ztype < 0)
           {
            if(r[j].high > hi)
              { broken = true; break; }
            if(r[j].high >= lo)
               touched = true;
           }
         else
           {
            if(r[j].low < lo)
              { broken = true; break; }
            if(r[j].low <= hi)
               touched = true;
           }
        }
      if(broken)
         continue;
      if(InpRequireFresh && touched)
         continue;

      //--- supply harus di atas harga, demand di bawah harga
      if(ztype < 0 && hi <= ask)
         continue;
      if(ztype > 0 && lo >= bid)
         continue;

      if(IsUsed(ztype, r[o].time))
         continue;

      SZone z;
      z.valid  = true;
      z.dir    = ztype;
      z.tStart = r[o + nb].time;
      z.tForm  = r[o].time;
      z.hi     = hi;
      z.lo     = lo;

      if(ztype < 0)
        {
         if(!sup.valid || (InpZonePick == PICK_NEAREST && ZoneDistance(z) < ZoneDistance(sup)))
            sup = z;
        }
      else
        {
         if(!dem.valid || (InpZonePick == PICK_NEAREST && ZoneDistance(z) < ZoneDistance(dem)))
            dem = z;
        }

      if(InpZonePick == PICK_MOST_RECENT && sup.valid && dem.valid)
         break;
     }
   return true;
  }

//+------------------------------------------------------------------+
//| Zona masih berlaku? (tidak ditembus, belum dipakai, belum kadaluarsa)
//+------------------------------------------------------------------+
bool ZoneAlive(const SZone &z)
  {
   if(!z.valid)
      return false;
   if(IsUsed(z.dir, z.tForm))
      return false;
   int sh = iBarShift(_Symbol, InpTF, z.tForm, false);
   if(sh < 0)
      return false;
   if(InpMaxZoneAgeBars > 0 && sh > InpMaxZoneAgeBars)
      return false;
   if(sh >= 1)
     {
      if(z.dir < 0)
        {
         int idx = iHighest(_Symbol, InpTF, MODE_HIGH, sh, 0);
         if(idx >= 0 && iHigh(_Symbol, InpTF, idx) > z.hi)
            return false;
        }
      else
        {
         int idx = iLowest(_Symbol, InpTF, MODE_LOW, sh, 0);
         if(idx >= 0 && iLow(_Symbol, InpTF, idx) < z.lo)
            return false;
        }
     }
   if(z.dir < 0 && SymbolInfoDouble(_Symbol, SYMBOL_BID) > z.hi)
      return false;
   if(z.dir > 0 && SymbolInfoDouble(_Symbol, SYMBOL_ASK) < z.lo)
      return false;
   return true;
  }

//+------------------------------------------------------------------+
//| Kerugian per 1 lot dari entry ke SL                              |
//+------------------------------------------------------------------+
double LossPerLot(const int side, const double entry, const double sl)
  {
   double p = 0;
   ENUM_ORDER_TYPE t = (side < 0) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
   if(OrderCalcProfit(t, _Symbol, 1.0, entry, sl, p))
      return MathAbs(p);
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0)
      return 0;
   return MathAbs(entry - sl) / ts * tv;
  }

void CalcLots(const int side, const double &px[], const double sl, double &lots[])
  {
   double base = InpFixedLot;
   if(InpLotMode == LOT_RISK_PERCENT)
     {
      double risk = AccountInfoDouble(ACCOUNT_BALANCE) * InpRiskPercent / 100.0;
      double sumW = 0, sumA = 0;
      for(int i = 0; i < g_layers; i++)
        {
         double loss = LossPerLot(side, px[i], sl);
         sumW += MathPow(InpLotMultiplier, i) * loss;
         sumA += InpLotAdd * i * loss;
        }
      base = (sumW > 0) ? (risk - sumA) / sumW : 0;
     }
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   if(base < vmin)
      g_lotWarn = true;
   for(int i = 0; i < g_layers; i++)
      lots[i] = NormLot(base * MathPow(InpLotMultiplier, i) + InpLotAdd * i);
  }

//+------------------------------------------------------------------+
//| Hitung semua level dari pasangan zona                            |
//+------------------------------------------------------------------+
bool BuildLevels(const SZone &sup, const SZone &dem)
  {
   double ceilP = sup.hi;
   double flrP  = dem.lo;
   double rng   = ceilP - flrP;
   if(rng <= 0)
     {
      g_status = "Ceiling di bawah Floor, menunggu zona baru";
      return false;
     }
   if(InpMinRange > 0 && rng < InpMinRange)
     {
      g_status = "Range " + P(rng) + " < minimal " + DoubleToString(InpMinRange, 2);
      return false;
     }
   if(InpMaxRange > 0 && rng > InpMaxRange)
     {
      g_status = "Range " + P(rng) + " > maksimal " + DoubleToString(InpMaxRange, 2);
      return false;
     }

   double depth = rng * InpEntryZonePct / 100.0;
   double areaS = ceilP - depth;
   double areaB = flrP + depth;
   double tp    = flrP + rng * InpTPPct / 100.0;
   double cl    = rng * InpCLPct / 100.0 + InpSLExtra;

   if(areaS - tp < InpMinTPDistance || tp - areaB < InpMinTPDistance)
     {
      g_status = "Jarak entry ke TP terlalu kecil";
      return false;
     }

   g_ceiling  = NormPrice(ceilP);
   g_floor    = NormPrice(flrP);
   g_range    = rng;
   g_areaSell = NormPrice(areaS);
   g_areaBuy  = NormPrice(areaB);
   g_tp       = NormPrice(tp);
   g_slSell   = NormPrice(ceilP + cl);
   g_slBuy    = NormPrice(flrP - cl);

   double spreadDepth = depth * InpLayerCoverPct / 100.0;
   for(int i = 0; i < g_layers; i++)
     {
      double frac = (g_layers == 1) ? 0.0 : (double)i / (g_layers - 1);
      g_sellPx[i] = NormPrice(areaS + spreadDepth * frac);
      g_buyPx[i]  = NormPrice(areaB - spreadDepth * frac);
     }

   g_lotWarn = false;
   CalcLots(-1, g_sellPx, g_slSell, g_sellLot);
   CalcLots(+1, g_buyPx, g_slBuy, g_buyLot);
   return true;
  }

//+------------------------------------------------------------------+
//| Hitung posisi & pending milik EA                                 |
//+------------------------------------------------------------------+
void CountOrders(int &posS, int &posB, int &penS, int &penB)
  {
   posS = posB = penS = penB = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic)
         continue;
      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_SELL)
         posS++;
      else
         posB++;
     }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;
      if(OrderGetInteger(ORDER_MAGIC) != InpMagic)
         continue;
      ENUM_ORDER_TYPE t = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(t == ORDER_TYPE_SELL_LIMIT)
         penS++;
      else
         if(t == ORDER_TYPE_BUY_LIMIT)
            penB++;
     }
  }

//+------------------------------------------------------------------+
//| Hapus pending: side -1 = sell, +1 = buy, 0 = semua               |
//+------------------------------------------------------------------+
void DeletePendings(const int side)
  {
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;
      if(OrderGetInteger(ORDER_MAGIC) != InpMagic)
         continue;
      ENUM_ORDER_TYPE t = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      bool isSell = (t == ORDER_TYPE_SELL_LIMIT);
      bool isBuy  = (t == ORDER_TYPE_BUY_LIMIT);
      if(!isSell && !isBuy)
         continue;
      if(side < 0 && !isSell)
         continue;
      if(side > 0 && !isBuy)
         continue;
      if(!trade.OrderDelete(tk))
         PrintFormat("Gagal hapus order #%I64u: %u %s", tk, trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }
  }

void CloseAllPositions()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic)
         continue;
      if(!trade.PositionClose(tk))
         PrintFormat("Gagal tutup posisi #%I64u: %u %s", tk, trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }
  }

//+------------------------------------------------------------------+
//| Pasang layer pending untuk satu sisi                             |
//+------------------------------------------------------------------+
void PlaceSide(const int side)
  {
   if(side < 0 && !InpTradeSell)
      return;
   if(side > 0 && !InpTradeBuy)
      return;
   if(TimeCurrent() < g_nextTry)
      return;

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double lvl = MathMax((double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
                        (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL));
   double minDist = lvl * _Point;

   ENUM_ORDER_TYPE_TIME ttype = ORDER_TIME_GTC;
   datetime exp = 0;
   if(InpPendingExpiryMin > 0 &&
      (SymbolInfoInteger(_Symbol, SYMBOL_EXPIRATION_MODE) & SYMBOL_EXPIRATION_SPECIFIED) != 0)
     {
      ttype = ORDER_TIME_SPECIFIED;
      exp   = TimeCurrent() + InpPendingExpiryMin * 60;
     }

   for(int i = 0; i < g_layers; i++)
     {
      bool ok = false;
      if(side < 0)
        {
         if(g_sellPlaced[i])
            continue;
         double p = g_sellPx[i];
         // Sell Limit harus di atas Bid; SL di atas entry; TP di bawah entry
         if(p - bid <= minDist || g_slSell - p <= minDist || p - g_tp <= minDist)
            continue;
         ok = trade.SellLimit(g_sellLot[i], p, _Symbol, g_slSell, g_tp, ttype, exp, LayerComment(-1, i));
        }
      else
        {
         if(g_buyPlaced[i])
            continue;
         double p = g_buyPx[i];
         // Buy Limit harus di bawah Ask; SL di bawah entry; TP di atas entry
         if(ask - p <= minDist || p - g_slBuy <= minDist || g_tp - p <= minDist)
            continue;
         ok = trade.BuyLimit(g_buyLot[i], p, _Symbol, g_slBuy, g_tp, ttype, exp, LayerComment(+1, i));
        }

      uint rc = trade.ResultRetcode();
      if(ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_PLACED))
        {
         if(side < 0)
            g_sellPlaced[i] = true;
         else
            g_buyPlaced[i] = true;
        }
      else
        {
         PrintFormat("Gagal pasang %s layer %d: %u %s",
                     (side < 0 ? "Sell Limit" : "Buy Limit"), i + 1, rc, trade.ResultRetcodeDescription());
         g_nextTry = TimeCurrent() + 15;
         return;
        }
     }
  }

//+------------------------------------------------------------------+
//| Proses posisi yang tertutup (TP / SL / manual)                   |
//+------------------------------------------------------------------+
void ProcessEvents(const int posS, const int posB)
  {
   if(g_evtSell && posS == 0)
     {
      if(g_setup)
         MarkUsed(g_sup);
      if(InpDeleteSideOnClose)
         DeletePendings(-1);
      if(g_evtSellSL && InpCancelAllOnSL)
         DeletePendings(0);
      g_evtSell = false;
      g_evtSellSL = false;
      g_forceDetect = true;
     }
   if(g_evtBuy && posB == 0)
     {
      if(g_setup)
         MarkUsed(g_dem);
      if(InpDeleteSideOnClose)
         DeletePendings(+1);
      if(g_evtBuySL && InpCancelAllOnSL)
         DeletePendings(0);
      g_evtBuy = false;
      g_evtBuySL = false;
      g_forceDetect = true;
     }
  }

//+------------------------------------------------------------------+
//| Tentukan / perbarui setup zona (hanya saat tidak ada posisi)     |
//+------------------------------------------------------------------+
void Reconcile()
  {
   bool supAlive = g_setup && ZoneAlive(g_sup);
   bool demAlive = g_setup && ZoneAlive(g_dem);

   if(g_newBar || g_forceDetect || (g_setup && (!supAlive || !demAlive)))
     {
      // jika data/ATR belum siap, coba lagi di tick berikutnya
      g_forceDetect = !DetectZones(g_candSup, g_candDem);
     }

   bool candSupOk = g_candSup.valid && ZoneAlive(g_candSup);
   bool candDemOk = g_candDem.valid && ZoneAlive(g_candDem);

   SZone ns, nd;
   ZoneReset(ns);
   ZoneReset(nd);

   if(supAlive)
     {
      ns = g_sup;
      if(InpUpdateBetterZone && candSupOk && IsBetter(g_candSup, g_sup))
         ns = g_candSup;
     }
   else
      if(candSupOk)
         ns = g_candSup;

   if(demAlive)
     {
      nd = g_dem;
      if(InpUpdateBetterZone && candDemOk && IsBetter(g_candDem, g_dem))
         nd = g_candDem;
     }
   else
      if(candDemOk)
         nd = g_candDem;

   if(!ns.valid || !nd.valid)
     {
      DeletePendings(0);   // termasuk pending sisa sesi sebelumnya
      if(g_setup)
        {
         g_setup = false;
         ObjectsDeleteAll(0, OBJ_PFX);
        }
      g_status = !ns.valid ? "Menunggu zona DBD (Sell) yang valid" : "Menunggu zona RBR (Buy) yang valid";
      return;
     }

   bool changed = (!g_setup || ns.tForm != g_sup.tForm || nd.tForm != g_dem.tForm);
   if(!changed)
      return;

   if(!BuildLevels(ns, nd))
     {
      // pasangan baru tidak layak: pertahankan setup lama jika masih berlaku
      if(g_setup && supAlive && demAlive && BuildLevels(g_sup, g_dem))
         return;
      if(g_setup)
        {
         DeletePendings(0);
         g_setup = false;
         ObjectsDeleteAll(0, OBJ_PFX);
        }
      return;
     }

   DeletePendings(0);
   g_sup   = ns;
   g_dem   = nd;
   g_setup = true;
   ResetPlaced();
   g_status = "Setup aktif";
   PrintFormat("Setup baru: Ceiling %s | Area Sell %s | TP %s | Area Buy %s | Floor %s | CL Sell %s | CL Buy %s",
               P(g_ceiling), P(g_areaSell), P(g_tp), P(g_areaBuy), P(g_floor), P(g_slSell), P(g_slBuy));
   Draw();
  }

//+------------------------------------------------------------------+
//| Filter                                                           |
//+------------------------------------------------------------------+
bool InTradingHours()
  {
   if(!InpUseTimeFilter)
      return true;
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int h = dt.hour;
   if(InpStartHour == InpEndHour)
      return true;
   if(InpStartHour < InpEndHour)
      return (h >= InpStartHour && h < InpEndHour);
   return (h >= InpStartHour || h < InpEndHour);
  }

bool FiltersOK(string &why)
  {
   if(g_dailyBlocked)
     { why = "Batas rugi harian tercapai"; return false; }
   if(!InTradingHours())
     { why = "Di luar jam trading"; return false; }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
     { why = "AutoTrading nonaktif"; return false; }
   double spread = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(InpMaxSpread > 0 && spread > InpMaxSpread)
     { why = "Spread terlalu lebar (" + P(spread) + ")"; return false; }
   return true;
  }

void DailyCheck()
  {
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(dt.day_of_year != g_dayOfYear)
     {
      g_dayOfYear    = dt.day_of_year;
      g_dayStartBal  = AccountInfoDouble(ACCOUNT_BALANCE);
      g_dailyBlocked = false;
     }
   if(InpMaxDailyLossPct > 0 && !g_dailyBlocked && g_dayStartBal > 0)
     {
      double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      if(eq <= g_dayStartBal * (1.0 - InpMaxDailyLossPct / 100.0))
        {
         g_dailyBlocked = true;
         DeletePendings(0);
         ResetPlaced();
         if(InpCloseOnDailyLoss)
            CloseAllPositions();
         Print("Batas rugi harian tercapai. EA berhenti memasang order sampai besok.");
        }
     }
  }

//+------------------------------------------------------------------+
//| Gambar di chart                                                  |
//+------------------------------------------------------------------+
void DrawRect(const string name, const datetime t1, const double p1, const datetime t2, const double p2, const color clr)
  {
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
   ObjectSetInteger(0, name, OBJPROP_TIME, 0, t1);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 0, p1);
   ObjectSetInteger(0, name, OBJPROP_TIME, 1, t2);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 1, p2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_FILL, true);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
  }

void DrawLevel(const string name, const double price, const color clr, const ENUM_LINE_STYLE style,
               const int width, const string label, const datetime tLabel)
  {
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_HLINE, 0, 0, price);
   ObjectSetDouble(0, name, OBJPROP_PRICE, price);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetString(0, name, OBJPROP_TOOLTIP, label + " " + P(price));
   if(label == "")
      return;
   string tn = name + "_T";
   if(ObjectFind(0, tn) < 0)
      ObjectCreate(0, tn, OBJ_TEXT, 0, tLabel, price);
   ObjectSetInteger(0, tn, OBJPROP_TIME, 0, tLabel);
   ObjectSetDouble(0, tn, OBJPROP_PRICE, 0, price);
   ObjectSetString(0, tn, OBJPROP_TEXT, label + "  " + P(price));
   ObjectSetInteger(0, tn, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, tn, OBJPROP_FONTSIZE, 8);
   ObjectSetInteger(0, tn, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
   ObjectSetInteger(0, tn, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, tn, OBJPROP_HIDDEN, true);
  }

void Draw()
  {
   if(!InpDraw || !g_setup)
      return;
   int      ps     = PeriodSeconds(_Period);
   datetime tNow   = iTime(_Symbol, _Period, 0);
   datetime tRight = tNow + ps * 20;
   datetime tLabel = tNow + ps * 3;

   DrawRect(OBJ_PFX + "SUP", g_sup.tStart, g_sup.hi, tRight, g_sup.lo, InpSupplyColor);
   DrawRect(OBJ_PFX + "DEM", g_dem.tStart, g_dem.hi, tRight, g_dem.lo, InpDemandColor);

   DrawLevel(OBJ_PFX + "CLS",  g_slSell,   InpCLColor,       STYLE_DOT,   1, "CL",        tLabel);
   DrawLevel(OBJ_PFX + "CEIL", g_ceiling,  InpCeilingColor,  STYLE_SOLID, 2, "Ceiling",   tLabel);
   DrawLevel(OBJ_PFX + "ASEL", g_areaSell, InpAreaSellColor, STYLE_SOLID, 1, "Area Sell", tLabel);
   DrawLevel(OBJ_PFX + "TP",   g_tp,       InpTPColor,       STYLE_DASH,  1, "TP",        tLabel);
   DrawLevel(OBJ_PFX + "ABUY", g_areaBuy,  InpAreaBuyColor,  STYLE_SOLID, 1, "Area Buy",  tLabel);
   DrawLevel(OBJ_PFX + "FLR",  g_floor,    InpFloorColor,    STYLE_SOLID, 2, "Floor",     tLabel);
   DrawLevel(OBJ_PFX + "CLB",  g_slBuy,    InpCLColor,       STYLE_DOT,   1, "CL",        tLabel);

   for(int i = 0; i < g_layers; i++)
     {
      DrawLevel(OBJ_PFX + "LS" + IntegerToString(i), g_sellPx[i], InpLayerColor, STYLE_DOT, 1, "", tLabel);
      DrawLevel(OBJ_PFX + "LB" + IntegerToString(i), g_buyPx[i],  InpLayerColor, STYLE_DOT, 1, "", tLabel);
     }
   ChartRedraw();
  }

void UpdatePanel(const string why)
  {
   if(!InpShowPanel)
      return;
   int posS, posB, penS, penB;
   CountOrders(posS, posB, penS, penB);

   string s = "SD RBR/DBD EA  |  " + _Symbol + "  " + EnumToString(InpTF) + "\n";
   s += "Status : " + (why != "" ? why : g_status) + "\n";
   if(g_setup)
     {
      s += "CL Sell   : " + P(g_slSell) + "\n";
      s += "Ceiling   : " + P(g_ceiling) + "\n";
      s += "Area Sell : " + P(g_areaSell) + "\n";
      s += "TP        : " + P(g_tp) + "\n";
      s += "Area Buy  : " + P(g_areaBuy) + "\n";
      s += "Floor     : " + P(g_floor) + "\n";
      s += "CL Buy    : " + P(g_slBuy) + "\n";
      s += "Range     : " + P(g_range) + "\n";
      string ls = "", lb = "";
      for(int i = 0; i < g_layers; i++)
        {
         ls += P(g_sellPx[i]) + "(" + DoubleToString(g_sellLot[i], 2) + ") ";
         lb += P(g_buyPx[i]) + "(" + DoubleToString(g_buyLot[i], 2) + ") ";
        }
      s += "Layer Sell: " + ls + "\n";
      s += "Layer Buy : " + lb + "\n";
      if(g_lotWarn)
         s += "PERINGATAN: lot hasil hitung < lot minimal, risiko nyata > setting\n";
     }
   s += StringFormat("Posisi Sell %d | Buy %d   Pending Sell %d | Buy %d", posS, posB, penS, penB);
   Comment(s);
  }

//+------------------------------------------------------------------+
//| Event EA                                                         |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpLayers < 1 || InpLayers > MAX_LAYERS)
     { Print("Jumlah layer harus 1 - ", MAX_LAYERS); return INIT_PARAMETERS_INCORRECT; }
   if(InpEntryZonePct <= 0 || InpEntryZonePct >= 50)
     { Print("Kedalaman area entry harus > 0 dan < 50%"); return INIT_PARAMETERS_INCORRECT; }
   if(InpTPPct <= InpEntryZonePct || InpTPPct >= 100.0 - InpEntryZonePct)
     { Print("Garis TP harus berada di antara Area Buy dan Area Sell"); return INIT_PARAMETERS_INCORRECT; }
   if(InpCLPct < 0 || InpLayerCoverPct < 0 || InpLayerCoverPct > 100)
     { Print("Nilai CL / sebaran layer tidak valid"); return INIT_PARAMETERS_INCORRECT; }
   if(InpBaseMin < 1 || InpBaseMax < InpBaseMin)
     { Print("Jumlah candle base tidak valid"); return INIT_PARAMETERS_INCORRECT; }
   if(InpLotMultiplier <= 0)
     { Print("Pengali lot harus > 0"); return INIT_PARAMETERS_INCORRECT; }

   g_layers = InpLayers;
   ArrayResize(g_sellPx, g_layers);
   ArrayResize(g_buyPx, g_layers);
   ArrayResize(g_sellLot, g_layers);
   ArrayResize(g_buyLot, g_layers);
   ArrayResize(g_sellPlaced, g_layers);
   ArrayResize(g_buyPlaced, g_layers);
   ResetPlaced();

   trade.SetExpertMagicNumber((ulong)InpMagic);
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetDeviationInPoints(InpDeviationPoints);
   trade.SetAsyncMode(false);
   trade.LogLevel(LOG_LEVEL_ERRORS);

   g_atrHandle = iATR(_Symbol, InpTF, InpATRPeriod);
   if(g_atrHandle == INVALID_HANDLE)
     { Print("Gagal membuat ATR"); return INIT_FAILED; }

   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      Print("PERINGATAN: akun bukan tipe HEDGING. Posisi Buy dan Sell akan saling netting.");

   ZoneReset(g_candSup);
   ZoneReset(g_candDem);
   ZoneReset(g_sup);
   ZoneReset(g_dem);
   g_setup       = false;
   g_forceDetect = true;
   g_lastBarTime = 0;
   g_status      = "Inisialisasi";
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   if(g_atrHandle != INVALID_HANDLE)
      IndicatorRelease(g_atrHandle);
   ObjectsDeleteAll(0, OBJ_PFX);
   Comment("");
  }

void OnTick()
  {
   datetime bt = iTime(_Symbol, InpTF, 0);
   g_newBar = (bt != g_lastBarTime);
   if(g_newBar)
      g_lastBarTime = bt;

   DailyCheck();

   int posS, posB, penS, penB;
   CountOrders(posS, posB, penS, penB);
   ProcessEvents(posS, posB);

   bool exposure = (posS + posB) > 0;
   if(!exposure)
      Reconcile();

   string why = "";
   bool ok = FiltersOK(why);

   if(!ok && !exposure && InpUseTimeFilter && InpDeleteOutsideHours && !InTradingHours())
     {
      if(penS + penB > 0)
         DeletePendings(0);
      ResetPlaced();
     }

   if(ok && g_setup)
     {
      if(posS == 0)
         PlaceSide(-1);
      if(posB == 0)
         PlaceSide(+1);
     }

   if(g_newBar && g_setup)
      Draw();

   UpdatePanel(ok ? "" : why);
  }

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;
   if(!HistoryDealSelect(trans.deal))
      return;
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol)
      return;

   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
      return;

   long type   = HistoryDealGetInteger(trans.deal, DEAL_TYPE);
   long reason = HistoryDealGetInteger(trans.deal, DEAL_REASON);
   long magic  = HistoryDealGetInteger(trans.deal, DEAL_MAGIC);

   if(magic != InpMagic)
     {
      // deal SL/TP tertentu tidak membawa magic: cek dari deal pembuka posisi
      long pid = HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
      bool mine = false;
      if(HistorySelectByPosition(pid))
        {
         for(int i = 0; i < HistoryDealsTotal(); i++)
           {
            ulong d = HistoryDealGetTicket(i);
            if(HistoryDealGetInteger(d, DEAL_ENTRY) == DEAL_ENTRY_IN)
              {
               mine = (HistoryDealGetInteger(d, DEAL_MAGIC) == InpMagic);
               break;
              }
           }
        }
      if(!mine)
         return;
     }

   // deal penutup BUY = menutup posisi SELL, dan sebaliknya
   if(type == DEAL_TYPE_BUY)
     {
      g_evtSell = true;
      if(reason == DEAL_REASON_SL)
         g_evtSellSL = true;
     }
   else
      if(type == DEAL_TYPE_SELL)
        {
         g_evtBuy = true;
         if(reason == DEAL_REASON_SL)
            g_evtBuySL = true;
        }
  }
//+------------------------------------------------------------------+
