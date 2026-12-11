//+------------------------------------------------------------------+
//|                                               SD_RBR_DBD_EA.mq5  |
//|  EA Supply & Demand + Panel kontrol                              |
//|   - Base dari Drop-Base-Drop (DBD) = zona SELL  -> Ceiling        |
//|   - Base dari Rally-Base-Rally (RBR) = zona BUY  -> Floor         |
//|   - Entry  = X% (default 25%) dari Ceiling / Floor                |
//|   - TP     = garis tengah (default 50%)                           |
//|   - Cut Loss (CL) = X% (default 7.5%) di luar Ceiling / Floor     |
//|   - Stoploss (SL broker) = X% (default 33.5%) di luar C / F       |
//|  Panel: mode lot % RISK / PIPS / FIXED, jumlah layer, pengali     |
//|  lot per layer, Floor/Ceiling auto atau manual, tombol manual     |
//|  Buy Limit / Sell Limit, Close All, Delete PO, Running Trades,    |
//|  daftar berita high impact (WIB) + filter berita untuk AUTO.      |
//+------------------------------------------------------------------+
#property copyright   "SD Zone EA"
#property version     "2.20"
#property description "Deteksi zona RBR (Buy) dan DBD (Sell), Buy/Sell Limit berlapis otomatis atau manual,"
#property description "TP di garis tengah, Cut Loss & Stoploss, dengan panel kontrol di chart."

#include <Trade/Trade.mqh>

//+------------------------------------------------------------------+
//| Enum                                                             |
//+------------------------------------------------------------------+
enum ENUM_LOT_MODE
  {
   LOT_RISK  = 0, // % Risk (total semua layer sampai Stoploss)
   LOT_PIPS  = 1, // $ per pip (layer dengan pengali 1)
   LOT_FIXED = 2  // Lot tetap (layer dengan pengali 1)
  };

enum ENUM_CL_MODE
  {
   CL_CANDLE_CLOSE = 0, // CL: tutup posisi jika candle close melewati garis CL
   CL_TOUCH        = 1, // CL: tutup posisi saat harga menyentuh garis CL
   CL_AS_SL        = 2  // CL dipakai sebagai SL broker (garis Stoploss diabaikan)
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
input bool            InpAutoTrade        = true;         // AUTO ON saat EA dipasang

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
input double          InpEntryZonePct     = 25.0;         // Entry: jarak dari Ceiling/Floor (%)
input double          InpTPPct            = 50.0;         // TP: posisi dari Floor (%)
input double          InpCLPct            = 7.5;          // Cut Loss: di luar Ceiling/Floor (%)
input double          InpSLPct            = 33.5;         // Stoploss: di luar Ceiling/Floor (%)
input ENUM_CL_MODE    InpCLMode           = CL_CANDLE_CLOSE; // Cara kerja Cut Loss
input double          InpSLExtra          = 0.0;          // Tambahan jarak Stoploss (harga)
input double          InpMinRange         = 3.0;          // Range minimal Ceiling-Floor (harga, untuk level auto)
input double          InpMaxRange         = 0.0;          // Range maksimal (harga, 0 = tanpa batas)
input double          InpMinTPDistance    = 1.0;          // Jarak minimal Entry ke TP (harga, untuk level auto)

input group "=== Layer & Lot (nilai awal panel) ==="
input bool            InpTradeSell        = true;         // AUTO: pasang Sell Limit (zona DBD)
input bool            InpTradeBuy         = true;         // AUTO: pasang Buy Limit (zona RBR)
input int             InpLayers           = 7;            // Jumlah layer per sisi (1-20)
input string          InpMultList         = "1,1,1,2,2,3,3"; // Pengali lot per layer (dipisah koma)
input double          InpLayerCoverPct    = 100.0;        // Sebaran layer di area entry (%, 100 = sampai Ceiling/Floor)
input ENUM_LOT_MODE   InpLotMode          = LOT_FIXED;    // Mode lot
input double          InpFixedLot         = 0.01;         // FIXED: lot dasar
input double          InpRiskPercent      = 2.0;          // % RISK: total risiko per sisi (% balance)
input double          InpMoneyPerPip      = 1.0;          // PIPS: nilai $ per pip
input double          InpPipSize          = 0.10;         // Ukuran 1 pip (harga, XAUUSD umumnya 0.10)
input double          InpMaxLot           = 5.0;          // Lot maksimal per order

input group "=== Manajemen Order ==="
input bool            InpDeleteSideOnClose = true;        // Hapus pending sisi yang sama setelah posisinya tertutup
input bool            InpCancelAllOnSL     = true;        // Jika CL / SL kena, hapus semua pending (dua sisi)
input int             InpPendingExpiryMin  = 0;           // Kedaluwarsa pending (menit, 0 = tidak)
input int             InpDeviationPoints   = 50;          // Deviasi harga (points)
input bool            InpTPShiftEnable     = true;        // Pindahkan TP ke garis Entry jika layer terakhir terisi
input int             InpTPShiftMinLayers  = 3;           // Aturan pindah TP berlaku jika jumlah layer lebih dari X

input group "=== Filter (AUTO) ==="
input double          InpMaxSpread         = 0.40;        // Spread maksimal saat memasang order (harga, 0 = off)
input bool            InpUseTimeFilter     = false;       // Gunakan filter jam (waktu server)
input int             InpStartHour         = 1;           // Jam mulai (0-23)
input int             InpEndHour           = 22;          // Jam selesai (0-23)
input bool            InpDeleteOutsideHours = true;       // Hapus pending di luar jam trading
input double          InpMaxDailyLossPct   = 0.0;         // Batas rugi harian (% equity, 0 = off)
input bool            InpCloseOnDailyLoss  = false;       // Tutup semua posisi jika batas rugi harian kena

input group "=== Filter Berita (AUTO) ==="
input bool            InpUseNewsFilter     = true;        // AUTO berhenti di sekitar berita
input int             InpNewsBeforeMin     = 30;          // Berhenti X menit sebelum berita
input int             InpNewsAfterMin      = 30;          // Berhenti X menit sesudah berita
input bool            InpNewsDeletePending = true;        // Hapus pending order saat jendela berita dimulai
input string          InpNewsCurrency      = "USD";       // Mata uang berita
input bool            InpNewsIncludeMedium = false;       // Ikutkan berita medium impact
input int             InpNewsLookaheadHours = 24;         // Tampilkan berita X jam ke depan
input int             InpNewsMaxRows       = 6;           // Baris maksimal daftar berita
input int             InpNewsTZHours       = 7;           // Zona waktu tampilan (jam dari GMT, WIB = 7)
input string          InpNewsTZLabel       = "WIB";       // Nama zona waktu

input group "=== Panel ==="
input bool            InpShowPanel         = true;        // Tampilkan panel
input int             InpPanelX            = 10;          // Posisi X panel (pixel)
input int             InpPanelY            = 30;          // Posisi Y panel (pixel)
input double          InpPanelScale        = 1.0;         // Skala panel (1.0 = normal)
input int             InpRunMaxRows        = 8;           // Baris maksimal Running Trades
input bool            InpRestorePanel      = true;        // Pulihkan isian panel terakhir saat EA dimuat ulang

input group "=== Tampilan Chart ==="
input bool            InpDraw              = true;        // Gambar zona & garis di chart
input color           InpSupplyColor       = C'255,205,210'; // Warna zona DBD (Sell)
input color           InpDemandColor       = C'200,235,225'; // Warna zona RBR (Buy)
input color           InpCeilingColor      = clrHotPink;  // Warna Ceiling
input color           InpAreaSellColor     = clrCrimson;  // Warna Entry Sell
input color           InpTPColor           = clrSlateBlue;// Warna TP
input color           InpAreaBuyColor      = clrTeal;     // Warna Entry Buy
input color           InpFloorColor        = clrLimeGreen;// Warna Floor
input color           InpCLColor           = clrTomato;   // Warna Cut Loss
input color           InpSLColor           = clrFireBrick;// Warna Stoploss
input color           InpLayerColor        = clrDarkCyan; // Warna garis layer

//+------------------------------------------------------------------+
//| Konstanta                                                        |
//+------------------------------------------------------------------+
#define OBJ_PFX    "SDZ_"
#define PNL_PFX    "SDP_"
#define MAX_LAYERS 20
#define PW         430

#define C_HDR      C'10,12,22'
#define C_LINE     C'35,95,220'
#define C_SEC      C'20,24,40'
#define C_BG       C'14,18,30'
#define C_TXT      C'205,210,225'
#define C_DIM      C'120,130,165'
#define C_GREEN    C'70,180,100'
#define C_RED      C'225,70,70'
#define C_EDITBG   C'8,10,18'
#define C_TABOFF   C'30,36,62'
#define C_TABON    C'40,120,65'

//+------------------------------------------------------------------+
//| Struktur & variabel global                                       |
//+------------------------------------------------------------------+
struct SZone
  {
   bool     valid;
   int      dir;      // -1 = supply (DBD), +1 = demand (RBR)
   datetime tStart;   // waktu candle base pertama (tertua)
   datetime tForm;    // waktu candle leg-out (ID zona)
   double   hi;       // high tertinggi base (wick ikut dihitung)
   double   lo;       // low terendah base (wick ikut dihitung)
  };

CTrade   trade;
int      g_atrHandle   = INVALID_HANDLE;
datetime g_lastBarTime = 0;
bool     g_newBar      = false;
bool     g_forceDetect = true;
datetime g_nextTry     = 0;

SZone    g_candSup, g_candDem;    // kandidat deteksi terakhir
SZone    g_sup, g_dem;            // zona auto yang sedang dipakai

//--- isian panel
bool     g_autoOn       = true;
int      g_lotMode      = LOT_FIXED;
double   g_lotFixed     = 0.01;
double   g_riskPct      = 2.0;
double   g_moneyPip     = 1.0;
int      g_layers       = 7;
string   g_multStr      = "1";
double   g_mult[MAX_LAYERS];
double   g_entryPct     = 25.0, g_tpPct = 50.0, g_clPct = 7.5, g_slPct = 33.5;
bool     g_ceilManual   = false, g_floorManual = false;
double   g_ceilManualPx = 0, g_floorManualPx = 0;
bool     g_unlock       = false;
bool     g_minMain      = false, g_minRun = false, g_showSet = false, g_showHelp = false;

//--- level
bool     g_haveCeil = false, g_haveFloor = false;
bool     g_lvBasic  = false;   // level bisa dihitung
bool     g_lvValid  = false;   // level lolos semua syarat (untuk AUTO)
double   g_ceiling = 0, g_floor = 0, g_range = 0;
double   g_areaSell = 0, g_areaBuy = 0, g_tp = 0;
double   g_clSell = 0, g_clBuy = 0, g_slSell = 0, g_slBuy = 0;
double   g_sellPx[MAX_LAYERS], g_buyPx[MAX_LAYERS], g_sellLot[MAX_LAYERS], g_buyLot[MAX_LAYERS];
bool     g_lotsOk  = false;
bool     g_lotWarn = false;
string   g_status  = "";

//--- order
string   g_placedSig = "";
bool     g_sellPlaced[MAX_LAYERS], g_buyPlaced[MAX_LAYERS];
double   g_placedClSell = 0, g_placedClBuy = 0;
datetime g_usedSup[], g_usedDem[];
bool     g_evtSell = false, g_evtBuy = false, g_evtSellSL = false, g_evtBuySL = false;
bool     g_clHitSell = false, g_clHitBuy = false;
int      g_dayOfYear = -1;
double   g_dayStartBal = 0;
bool     g_dailyBlocked = false;

//--- panel
double   g_sc = 1.0;
int      g_runY = 0;
string   g_drawSig = "";
string   g_txtFloor = "~", g_txtCeil = "~";
int      g_lastNewsY = -1;
bool     g_minNews = false;
bool     g_sellDone = false, g_buyDone = false;   // sisi sudah selesai untuk setup ini

//--- data layer saat order dipasang (untuk aturan pindah TP)
int      g_plLayersSell = 0, g_plLayersBuy = 0;
double   g_plLastSell = 0, g_plLastBuy = 0;      // harga layer terakhir (dekat Ceiling/Floor)
double   g_plEntrySell = 0, g_plEntryBuy = 0;    // harga garis Entry
bool     g_tpShiftSell = false, g_tpShiftBuy = false;

//--- berita
struct SNews
  {
   datetime t;       // waktu server
   string   name;
   bool     high;
  };
SNews    g_news[];
bool     g_calOK = false;
string   g_calMsg = "Memuat kalender...";
datetime g_newsLoaded = 0;
long     g_srvOffset = 0;
bool     g_newsBlocked = false;
datetime g_newsEnd = 0;
datetime g_newsPurgedFor = 0;
bool     g_detOK = false;      // deteksi zona pertama sudah berhasil

//+------------------------------------------------------------------+
//| Helper umum                                                      |
//+------------------------------------------------------------------+
string U(const ushort c) { return ShortToString(c); }
string SYM_UP()   { return U(0x25B2); }
string SYM_DN()   { return U(0x25BC); }
string SYM_DOT()  { return U(0x25CF); }
string SYM_MID()  { return U(0x00B7); }

void ZoneReset(SZone &z)
  {
   z.valid = false; z.dir = 0; z.tStart = 0; z.tForm = 0; z.hi = 0; z.lo = 0;
  }

string P(const double v) { return DoubleToString(v, _Digits); }

double NormPrice(const double p)
  {
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0)
      ts = _Point;
   return NormalizeDouble(MathRound(p / ts) * ts, _Digits);
  }

int LotDigits()
  {
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0 || step >= 1.0)
      return 0;
   return (int)MathCeil(-MathLog10(step) - 1e-9);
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
   return NormalizeDouble(lot, LotDigits());
  }

string FmtNum(const double v)
  {
   string s = DoubleToString(v, 2);
   while(StringLen(s) > 1 && StringFind(s, ".") >= 0 && StringSubstr(s, StringLen(s) - 1) == "0")
      s = StringSubstr(s, 0, StringLen(s) - 1);
   if(StringSubstr(s, StringLen(s) - 1) == ".")
      s = StringSubstr(s, 0, StringLen(s) - 1);
   return s;
  }

double ParseNum(string t)
  {
   StringReplace(t, ",", ".");
   StringTrimLeft(t);
   StringTrimRight(t);
   return StringToDouble(t);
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

void MarkSideDone(const int side)
  {
   if(side < 0)
     {
      ArrayInitialize(g_sellPlaced, true);
      g_sellDone = true;
     }
   else
     {
      ArrayInitialize(g_buyPlaced, true);
      g_buyDone = true;
     }
  }

//--- pengali lot per layer, contoh "1,1,1,2,2,3,3"
void ParseMult(const string s)
  {
   string parts[];
   int n = StringSplit(s, ',', parts);
   double vals[];
   int k = 0;
   for(int i = 0; i < n; i++)
     {
      double v = ParseNum(parts[i]);
      if(v <= 0)
         continue;
      ArrayResize(vals, k + 1);
      vals[k++] = v;
     }
   for(int i = 0; i < MAX_LAYERS; i++)
      g_mult[i] = (k == 0) ? 1.0 : (i < k ? vals[i] : vals[k - 1]);
   if(k == 0)
     {
      g_multStr = "1";
      return;
     }
   g_multStr = "";
   for(int i = 0; i < k; i++)
      g_multStr += (i > 0 ? "," : "") + FmtNum(vals[i]);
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
      return true;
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
   if(cand.tForm == cur.tForm)
      return false;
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
      int outDir = 0;
      if(IsLeg(r[o], atr[o], +1))
         outDir = +1;
      else
         if(IsLeg(r[o], atr[o], -1))
            outDir = -1;
         else
            continue;

      int nb = 0;
      while(nb < InpBaseMax && o + 1 + nb < n && IsBase(r[o + 1 + nb], atr[o + 1 + nb]))
         nb++;
      if(nb < InpBaseMin)
         continue;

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
         ztype = +1;                                   // RBR
      else
         if(inDir == -1 && outDir == -1)
            ztype = -1;                                // DBD
         else
            if(InpAllowReversal && inDir == -1 && outDir == +1)
               ztype = +1;                             // DBR
            else
               if(InpAllowReversal && inDir == +1 && outDir == -1)
                  ztype = -1;                          // RBD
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

double EffCeil()  { return g_ceilManual  ? g_ceilManualPx  : (g_sup.valid ? g_sup.hi : 0); }
double EffFloor() { return g_floorManual ? g_floorManualPx : (g_dem.valid ? g_dem.lo : 0); }

bool RangeOK(const double c, const double f)
  {
   if(c <= 0 || f <= 0)
      return true;
   double r = c - f;
   if(r <= 0)
      return false;
   if(InpMinRange > 0 && r < InpMinRange)
      return false;
   if(InpMaxRange > 0 && r > InpMaxRange)
      return false;
   return true;
  }

//--- pilih zona auto (dipanggil hanya saat tidak ada posisi)
void UpdateAutoZones()
  {
   bool supAlive = ZoneAlive(g_sup);
   bool demAlive = ZoneAlive(g_dem);

   if(g_newBar || g_forceDetect || (g_sup.valid && !supAlive) || (g_dem.valid && !demAlive))
     {
      g_forceDetect = !DetectZones(g_candSup, g_candDem);
      if(!g_forceDetect)
         g_detOK = true;
     }

   bool cs = g_candSup.valid && ZoneAlive(g_candSup);
   bool cd = g_candDem.valid && ZoneAlive(g_candDem);

   if(!demAlive)
     {
      if(cd)
         g_dem = g_candDem;
      else
         ZoneReset(g_dem);
     }
   else
      if(InpUpdateBetterZone && cd && IsBetter(g_candDem, g_dem) && RangeOK(EffCeil(), g_candDem.lo))
         g_dem = g_candDem;

   if(!supAlive)
     {
      if(cs)
         g_sup = g_candSup;
      else
         ZoneReset(g_sup);
     }
   else
      if(InpUpdateBetterZone && cs && IsBetter(g_candSup, g_sup) && RangeOK(g_candSup.hi, EffFloor()))
         g_sup = g_candSup;
  }

//+------------------------------------------------------------------+
//| Lot                                                              |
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

double HardSL(const int side)
  {
   if(InpCLMode == CL_AS_SL)
      return (side < 0) ? g_clSell : g_clBuy;
   return (side < 0) ? g_slSell : g_slBuy;
  }

void CalcLots()
  {
   g_lotsOk  = false;
   g_lotWarn = false;
   double baseS = 0, baseB = 0;

   if(g_lotMode == LOT_FIXED)
      baseS = baseB = g_lotFixed;
   else
      if(g_lotMode == LOT_PIPS)
        {
         double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
         double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
         double pipVal = (ts > 0) ? tv * InpPipSize / ts : 0;   // nilai 1 pip untuk 1 lot
         baseS = baseB = (pipVal > 0) ? g_moneyPip / pipVal : 0;
        }
      else
        {
         if(!g_lvBasic)
            return;
         double risk = AccountInfoDouble(ACCOUNT_BALANCE) * g_riskPct / 100.0;
         double sumS = 0, sumB = 0;
         for(int i = 0; i < g_layers; i++)
           {
            sumS += g_mult[i] * LossPerLot(-1, g_sellPx[i], HardSL(-1));
            sumB += g_mult[i] * LossPerLot(+1, g_buyPx[i], HardSL(+1));
           }
         baseS = (sumS > 0) ? risk / sumS : 0;
         baseB = (sumB > 0) ? risk / sumB : 0;
        }

   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   for(int i = 0; i < g_layers; i++)
     {
      if(baseS * g_mult[i] < vmin - 1e-9 || baseB * g_mult[i] < vmin - 1e-9)
         g_lotWarn = true;
      g_sellLot[i] = NormLot(baseS * g_mult[i]);
      g_buyLot[i]  = NormLot(baseB * g_mult[i]);
     }
   g_lotsOk = true;
  }

//+------------------------------------------------------------------+
//| Hitung semua level dari Ceiling & Floor                          |
//+------------------------------------------------------------------+
void ComputeLevels()
  {
   g_ceiling   = EffCeil();
   g_floor     = EffFloor();
   g_haveCeil  = (g_ceiling > 0);
   g_haveFloor = (g_floor > 0);
   g_lvBasic   = false;
   g_lvValid   = false;

   if(!g_haveCeil || !g_haveFloor || g_ceiling <= g_floor)
     {
      if(!g_haveCeil)
         g_status = g_ceilManual ? "Isi harga Ceiling" : "Menunggu zona DBD (Ceiling)";
      else
         if(!g_haveFloor)
            g_status = g_floorManual ? "Isi harga Floor" : "Menunggu zona RBR (Floor)";
         else
            g_status = "Ceiling harus di atas Floor";
      CalcLots();
      return;
     }

   double rng = g_ceiling - g_floor;
   g_range    = rng;
   double depth = rng * g_entryPct / 100.0;
   g_areaSell = NormPrice(g_ceiling - depth);
   g_areaBuy  = NormPrice(g_floor + depth);
   g_tp       = NormPrice(g_floor + rng * g_tpPct / 100.0);
   g_clSell   = NormPrice(g_ceiling + rng * g_clPct / 100.0);
   g_clBuy    = NormPrice(g_floor - rng * g_clPct / 100.0);
   g_slSell   = NormPrice(g_ceiling + rng * g_slPct / 100.0 + InpSLExtra);
   g_slBuy    = NormPrice(g_floor - rng * g_slPct / 100.0 - InpSLExtra);

   double spreadDepth = depth * InpLayerCoverPct / 100.0;
   for(int i = 0; i < g_layers; i++)
     {
      double frac = (g_layers == 1) ? 0.0 : (double)i / (g_layers - 1);
      g_sellPx[i] = NormPrice(g_ceiling - depth + spreadDepth * frac);
      g_buyPx[i]  = NormPrice(g_floor + depth - spreadDepth * frac);
     }
   g_lvBasic = true;
   CalcLots();

   // syarat tambahan hanya jika ada level yang diambil otomatis
   if(!g_ceilManual || !g_floorManual)
     {
      if(!RangeOK(g_ceiling, g_floor))
        {
         g_status = "Range " + P(rng) + " di luar batas min/maks";
         return;
        }
      if(g_areaSell - g_tp < InpMinTPDistance || g_tp - g_areaBuy < InpMinTPDistance)
        {
         g_status = "Jarak Entry ke TP terlalu kecil";
         return;
        }
     }
   g_lvValid = true;
   g_status  = "Setup siap";
  }

string MakeSig()
  {
   return P(g_ceiling) + "|" + P(g_floor) + "|" +
          StringFormat("%.2f|%.2f|%.2f|%.2f|%d|%d|%.4f|%.4f|%.4f|", g_entryPct, g_tpPct, g_clPct, g_slPct,
                       g_layers, g_lotMode, g_lotFixed, g_riskPct, g_moneyPip) + g_multStr;
  }

//+------------------------------------------------------------------+
//| Order                                                            |
//+------------------------------------------------------------------+
void CountOrders(int &posS, int &posB, int &penS, int &penB)
  {
   posS = posB = penS = penB = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic)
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
      if(OrderGetString(ORDER_SYMBOL) != _Symbol || OrderGetInteger(ORDER_MAGIC) != InpMagic)
         continue;
      ENUM_ORDER_TYPE t = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(t == ORDER_TYPE_SELL_LIMIT)
         penS++;
      else
         if(t == ORDER_TYPE_BUY_LIMIT)
            penB++;
     }
  }

//--- side -1 = sell, +1 = buy, 0 = semua
void DeletePendings(const int side)
  {
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol || OrderGetInteger(ORDER_MAGIC) != InpMagic)
         continue;
      ENUM_ORDER_TYPE t = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      bool isSell = (t == ORDER_TYPE_SELL_LIMIT);
      bool isBuy  = (t == ORDER_TYPE_BUY_LIMIT);
      if(!isSell && !isBuy)
         continue;
      if((side < 0 && !isSell) || (side > 0 && !isBuy))
         continue;
      if(!trade.OrderDelete(tk))
         PrintFormat("Gagal hapus order #%I64u: %u %s", tk, trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }
  }

void ClosePositions(const int side)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic)
         continue;
      bool isSell = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_SELL);
      if((side < 0 && !isSell) || (side > 0 && isSell))
         continue;
      if(!trade.PositionClose(tk))
         PrintFormat("Gagal tutup posisi #%I64u: %u %s", tk, trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }
  }

//--- pasang layer satu sisi; manual = dari tombol panel
int PlaceSide(const int side, const bool manual)
  {
   if(!g_lvBasic || !g_lotsOk)
      return 0;
   if(!manual)
     {
      if(side < 0 && !InpTradeSell)
         return 0;
      if(side > 0 && !InpTradeBuy)
         return 0;
      if((side < 0 && g_sellDone) || (side > 0 && g_buyDone))
         return 0;
      if(TimeCurrent() < g_nextTry)
         return 0;
     }

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double lvl = MathMax((double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
                        (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL));
   double minDist = lvl * _Point;
   double sl = HardSL(side);

   ENUM_ORDER_TYPE_TIME ttype = ORDER_TIME_GTC;
   datetime exp = 0;
   if(InpPendingExpiryMin > 0 &&
      (SymbolInfoInteger(_Symbol, SYMBOL_EXPIRATION_MODE) & SYMBOL_EXPIRATION_SPECIFIED) != 0)
     {
      ttype = ORDER_TIME_SPECIFIED;
      exp   = TimeCurrent() + InpPendingExpiryMin * 60;
     }

   int placed = 0;
   for(int i = 0; i < g_layers; i++)
     {
      bool ok = false;
      if(side < 0)
        {
         if(g_sellPlaced[i])
            continue;
         double p = g_sellPx[i];
         if(p - bid <= minDist || sl - p <= minDist || p - g_tp <= minDist)
            continue;
         ok = trade.SellLimit(g_sellLot[i], p, _Symbol, sl, g_tp, ttype, exp, LayerComment(-1, i));
        }
      else
        {
         if(g_buyPlaced[i])
            continue;
         double p = g_buyPx[i];
         if(ask - p <= minDist || p - sl <= minDist || g_tp - p <= minDist)
            continue;
         ok = trade.BuyLimit(g_buyLot[i], p, _Symbol, sl, g_tp, ttype, exp, LayerComment(+1, i));
        }

      uint rc = trade.ResultRetcode();
      if(ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_PLACED))
        {
         placed++;
         if(side < 0)
           {
            g_sellPlaced[i] = true;
            g_placedClSell  = g_clSell;
            g_plLayersSell  = g_layers;
            g_plLastSell    = g_sellPx[g_layers - 1];
            g_plEntrySell   = g_areaSell;
           }
         else
           {
            g_buyPlaced[i] = true;
            g_placedClBuy  = g_clBuy;
            g_plLayersBuy  = g_layers;
            g_plLastBuy    = g_buyPx[g_layers - 1];
            g_plEntryBuy   = g_areaBuy;
           }
        }
      else
        {
         PrintFormat("Gagal pasang %s layer %d: %u %s",
                     (side < 0 ? "Sell Limit" : "Buy Limit"), i + 1, rc, trade.ResultRetcodeDescription());
         if(!manual)
           {
            g_nextTry = TimeCurrent() + 15;
            break;
           }
        }
     }
   if(placed > 0)
      SaveState();
   return placed;
  }

//--- tombol BUY LIMIT / SELL LIMIT di panel
void ManualPlace(const int side)
  {
   ComputeLevels();
   if(!g_lvBasic)
     {
      Alert("SD EA: level belum lengkap - ", g_status);
      return;
     }
   DeletePendings(side);
   if(side < 0)
     { ArrayInitialize(g_sellPlaced, false); g_sellDone = false; }
   else
     { ArrayInitialize(g_buyPlaced, false);  g_buyDone = false; }
   int n = PlaceSide(side, true);
   PrintFormat("Manual %s: %d dari %d layer terpasang", (side < 0 ? "SELL LIMIT" : "BUY LIMIT"), n, g_layers);
   if(n < g_layers)
      Print("Layer yang tidak terpasang: harga sudah melewati level layer atau terlalu dekat (stops level).");
  }

//+------------------------------------------------------------------+
//| Cut Loss (soft) & event posisi tertutup                          |
//+------------------------------------------------------------------+
void CheckCutLoss(const int posS, const int posB)
  {
   if(InpCLMode == CL_AS_SL)
      return;
   if(posS > 0 && g_placedClSell > 0)
     {
      bool hit = (InpCLMode == CL_TOUCH) ? (SymbolInfoDouble(_Symbol, SYMBOL_ASK) >= g_placedClSell)
                 : (g_newBar && iClose(_Symbol, InpTF, 1) > g_placedClSell);
      if(hit)
        {
         Print("Cut Loss SELL kena di ", P(g_placedClSell), ", menutup semua posisi Sell");
         g_clHitSell = true;
         ClosePositions(-1);
        }
     }
   if(posB > 0 && g_placedClBuy > 0)
     {
      bool hit = (InpCLMode == CL_TOUCH) ? (SymbolInfoDouble(_Symbol, SYMBOL_BID) <= g_placedClBuy)
                 : (g_newBar && iClose(_Symbol, InpTF, 1) < g_placedClBuy);
      if(hit)
        {
         Print("Cut Loss BUY kena di ", P(g_placedClBuy), ", menutup semua posisi Buy");
         g_clHitBuy = true;
         ClosePositions(+1);
        }
     }
  }

//+------------------------------------------------------------------+
//| Aturan pindah TP: jika layer terakhir (di Ceiling/Floor) terisi, |
//| TP semua posisi sisi itu dipindah ke garis Entry Sell/Buy        |
//+------------------------------------------------------------------+
void TPShiftSide(const int side, const int pos)
  {
   if(pos == 0)
     {
      if(side < 0)
         g_tpShiftSell = false;
      else
         g_tpShiftBuy = false;
      return;
     }
   int    n       = (side < 0) ? g_plLayersSell : g_plLayersBuy;
   double lastPx  = (side < 0) ? g_plLastSell   : g_plLastBuy;
   double entryPx = (side < 0) ? g_plEntrySell  : g_plEntryBuy;
   if(n <= InpTPShiftMinLayers || n < 2 || lastPx <= 0 || entryPx <= 0)
      return;

   bool active = (side < 0) ? g_tpShiftSell : g_tpShiftBuy;
   if(!active)
     {
      //--- deteksi layer terakhir sudah terisi (dari komentar, atau dari harga open)
      string lc  = LayerComment(side, n - 1);
      double tol = MathMax(MathAbs(lastPx - entryPx) / (n - 1) * 0.5, 5 * _Point);
      for(int i = PositionsTotal() - 1; i >= 0 && !active; i--)
        {
         ulong tk = PositionGetTicket(i);
         if(tk == 0)
            continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic)
            continue;
         bool isSell = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_SELL);
         if(isSell != (side < 0))
            continue;
         double op = PositionGetDouble(POSITION_PRICE_OPEN);
         if(PositionGetString(POSITION_COMMENT) == lc ||
            (side < 0 && op >= lastPx - tol) || (side > 0 && op <= lastPx + tol))
            active = true;
        }
      if(!active)
         return;
      if(side < 0)
         g_tpShiftSell = true;
      else
         g_tpShiftBuy = true;
      PrintFormat("Layer terakhir %s terisi: TP semua posisi %s dipindah ke garis Entry %s",
                  (side < 0 ? "SELL" : "BUY"), (side < 0 ? "Sell" : "Buy"), P(entryPx));
      SaveState();
     }

   //--- pindahkan TP (atau tutup jika harga sudah melewati garis Entry)
   double tp   = NormPrice(entryPx);
   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick <= 0)
      tick = _Point;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic)
         continue;
      bool isSell = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_SELL);
      if(isSell != (side < 0))
         continue;
      if(MathAbs(PositionGetDouble(POSITION_TP) - tp) < tick / 2)
         continue;
      if((side < 0 && ask <= tp) || (side > 0 && bid >= tp))
        {
         if(!trade.PositionClose(tk))
            PrintFormat("Gagal tutup posisi #%I64u di garis Entry: %u %s", tk, trade.ResultRetcode(), trade.ResultRetcodeDescription());
        }
      else
         if(!trade.PositionModify(tk, PositionGetDouble(POSITION_SL), tp))
            PrintFormat("Gagal pindah TP posisi #%I64u: %u %s", tk, trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }
  }

void CheckTPShift(const int posS, const int posB)
  {
   if(!InpTPShiftEnable)
      return;
   TPShiftSide(-1, posS);
   TPShiftSide(+1, posB);
  }

void ProcessEvents(const int posS, const int posB)
  {
   if(g_evtSell && posS == 0)
     {
      bool loss = g_evtSellSL || g_clHitSell;
      if(!g_ceilManual)
         MarkUsed(g_sup);
      MarkSideDone(-1);
      if(InpDeleteSideOnClose)
         DeletePendings(-1);
      if(loss && InpCancelAllOnSL)
        {
         DeletePendings(0);
         MarkSideDone(+1);
        }
      g_evtSell = g_evtSellSL = g_clHitSell = false;
      g_forceDetect = true;
     }
   if(g_evtBuy && posB == 0)
     {
      bool loss = g_evtBuySL || g_clHitBuy;
      if(!g_floorManual)
         MarkUsed(g_dem);
      MarkSideDone(+1);
      if(InpDeleteSideOnClose)
         DeletePendings(+1);
      if(loss && InpCancelAllOnSL)
        {
         DeletePendings(0);
         MarkSideDone(-1);
        }
      g_evtBuy = g_evtBuySL = g_clHitBuy = false;
      g_forceDetect = true;
     }
  }

//+------------------------------------------------------------------+
//| Mesin AUTO                                                       |
//+------------------------------------------------------------------+
void AutoEngine(const int posS, const int posB, const bool filtersOk)
  {
   if(!g_autoOn || !g_detOK)
      return;
   bool exposure = (posS + posB) > 0;

   if(!g_lvValid)
     {
      if(!exposure && g_placedSig != "")
        {
         DeletePendings(0);
         g_placedSig = "";
        }
      return;
     }

   string sig = MakeSig();
   if(sig != g_placedSig)
     {
      if(exposure)
         return;               // level dikunci selama ada posisi
      DeletePendings(0);
      ResetPlaced();
      g_sellDone = g_buyDone = false;
      g_placedSig = sig;
      PrintFormat("Setup: Ceiling %s | Entry Sell %s | TP %s | Entry Buy %s | Floor %s | CL %s / %s | SL %s / %s",
                  P(g_ceiling), P(g_areaSell), P(g_tp), P(g_areaBuy), P(g_floor),
                  P(g_clSell), P(g_clBuy), P(g_slSell), P(g_slBuy));
     }
   if(!filtersOk)
      return;
   if(posS == 0)
      PlaceSide(-1, false);
   if(posB == 0)
      PlaceSide(+1, false);
  }

//+------------------------------------------------------------------+
//| Filter                                                           |
//+------------------------------------------------------------------+
bool InTradingHours()
  {
   if(!InpUseTimeFilter || InpStartHour == InpEndHour)
      return true;
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int h = dt.hour;
   if(InpStartHour < InpEndHour)
      return (h >= InpStartHour && h < InpEndHour);
   return (h >= InpStartHour || h < InpEndHour);
  }

bool FiltersOK(string &why)
  {
   if(g_dailyBlocked)
     { why = "Batas rugi harian tercapai"; return false; }
   if(g_newsBlocked)
     { why = "NEWS: AUTO berhenti s/d " + FmtHM(g_newsEnd) + " " + InpNewsTZLabel; return false; }
   if(!InTradingHours())
     { why = "Di luar jam trading"; return false; }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
     { why = "Algo Trading nonaktif"; return false; }
   double spread = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(InpMaxSpread > 0 && spread > InpMaxSpread)
     { why = "Spread lebar (" + P(spread) + ")"; return false; }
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
      if(AccountInfoDouble(ACCOUNT_EQUITY) <= g_dayStartBal * (1.0 - InpMaxDailyLossPct / 100.0))
        {
         g_dailyBlocked = true;
         DeletePendings(0);
         ResetPlaced();
         if(InpCloseOnDailyLoss)
            ClosePositions(0);
         Print("Batas rugi harian tercapai. AUTO berhenti sampai besok.");
        }
     }
  }

//+------------------------------------------------------------------+
//| Berita (kalender ekonomi MQL5)                                   |
//+------------------------------------------------------------------+
void CalcServerOffset()
  {
   long off = (long)TimeTradeServer() - (long)TimeGMT();
   g_srvOffset = (long)MathRound(off / 900.0) * 900;
  }

datetime ToLocalTZ(const datetime tServer)
  {
   return (datetime)((long)tServer - g_srvOffset + (long)InpNewsTZHours * 3600);
  }

string FmtHM(const datetime tServer)
  {
   MqlDateTime dt;
   TimeToStruct(ToLocalTZ(tServer), dt);
   return StringFormat("%02d:%02d", dt.hour, dt.min);
  }

string FmtDayHM(const datetime tServer)
  {
   MqlDateTime dt;
   TimeToStruct(ToLocalTZ(tServer), dt);
   string days[] = {"Min", "Sen", "Sel", "Rab", "Kam", "Jum", "Sab"};
   return StringFormat("%s %02d:%02d", days[dt.day_of_week], dt.hour, dt.min);
  }

void LoadNews()
  {
   g_newsLoaded = TimeTradeServer();
   ArrayResize(g_news, 0);
   if(MQLInfoInteger(MQL_TESTER))
     {
      g_calOK  = false;
      g_calMsg = "Kalender berita tidak tersedia di Strategy Tester";
      return;
     }
   CalcServerOffset();
   datetime now  = TimeTradeServer();
   datetime from = now - (InpNewsAfterMin + 60) * 60;
   datetime to   = now + InpNewsLookaheadHours * 3600;

   MqlCalendarValue vals[];
   ResetLastError();
   int n   = CalendarValueHistory(vals, from, to, NULL, InpNewsCurrency);
   int err = GetLastError();
   if(n <= 0 && err != 0 && err != 5402)   // 5402 = tidak ada data
     {
      g_calOK  = false;
      g_calMsg = "Gagal memuat kalender (error " + IntegerToString(err) + ")";
      return;
     }
   g_calOK  = true;
   g_calMsg = "";

   int k = 0;
   for(int i = 0; i < n; i++)
     {
      MqlCalendarEvent ev;
      if(!CalendarEventById(vals[i].event_id, ev))
         continue;
      bool high = (ev.importance == CALENDAR_IMPORTANCE_HIGH);
      bool med  = (ev.importance == CALENDAR_IMPORTANCE_MODERATE);
      if(!high && !(InpNewsIncludeMedium && med))
         continue;
      ArrayResize(g_news, k + 1);
      g_news[k].t    = vals[i].time;
      g_news[k].name = ev.name;
      g_news[k].high = high;
      k++;
     }
   //--- urutkan berdasarkan waktu
   for(int i = 1; i < k; i++)
      for(int j = i; j > 0 && g_news[j].t < g_news[j - 1].t; j--)
        {
         datetime tt = g_news[j].t;
         string   nn = g_news[j].name;
         bool     hh = g_news[j].high;
         g_news[j].t    = g_news[j - 1].t;
         g_news[j].name = g_news[j - 1].name;
         g_news[j].high = g_news[j - 1].high;
         g_news[j - 1].t    = tt;
         g_news[j - 1].name = nn;
         g_news[j - 1].high = hh;
        }
  }

//--- apakah sekarang di dalam jendela berita (X mnt sebelum s/d X mnt sesudah)
void UpdateNewsBlock()
  {
   g_newsBlocked = false;
   g_newsEnd     = 0;
   if(!InpUseNewsFilter || !g_calOK)
      return;
   datetime now = TimeTradeServer();
   for(int i = 0; i < ArraySize(g_news); i++)
     {
      datetime st = g_news[i].t - InpNewsBeforeMin * 60;
      datetime en = g_news[i].t + InpNewsAfterMin * 60;
      if(now >= st && now <= en)
        {
         g_newsBlocked = true;
         if(en > g_newsEnd)
            g_newsEnd = en;
        }
     }
  }

//+------------------------------------------------------------------+
//| Simpan / muat isian panel                                        |
//+------------------------------------------------------------------+
string StateFile() { return "SDZ_" + _Symbol + "_" + IntegerToString(InpMagic) + ".txt"; }

void SaveState()
  {
   if(MQLInfoInteger(MQL_TESTER))
      return;
   int h = FileOpen(StateFile(), FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE)
      return;
   FileWriteString(h, "auto="      + (g_autoOn ? "1" : "0") + "\n");
   FileWriteString(h, "lotmode="   + IntegerToString(g_lotMode) + "\n");
   FileWriteString(h, "lotfixed="  + DoubleToString(g_lotFixed, 4) + "\n");
   FileWriteString(h, "risk="      + DoubleToString(g_riskPct, 4) + "\n");
   FileWriteString(h, "mpp="       + DoubleToString(g_moneyPip, 4) + "\n");
   FileWriteString(h, "layers="    + IntegerToString(g_layers) + "\n");
   FileWriteString(h, "mult="      + g_multStr + "\n");
   FileWriteString(h, "entry="     + DoubleToString(g_entryPct, 4) + "\n");
   FileWriteString(h, "tp="        + DoubleToString(g_tpPct, 4) + "\n");
   FileWriteString(h, "cl="        + DoubleToString(g_clPct, 4) + "\n");
   FileWriteString(h, "sl="        + DoubleToString(g_slPct, 4) + "\n");
   FileWriteString(h, "ceilman="   + (g_ceilManual ? "1" : "0") + "\n");
   FileWriteString(h, "ceilpx="    + DoubleToString(g_ceilManualPx, _Digits) + "\n");
   FileWriteString(h, "floorman="  + (g_floorManual ? "1" : "0") + "\n");
   FileWriteString(h, "floorpx="   + DoubleToString(g_floorManualPx, _Digits) + "\n");
   FileWriteString(h, "unlock="    + (g_unlock ? "1" : "0") + "\n");
   FileWriteString(h, "minmain="   + (g_minMain ? "1" : "0") + "\n");
   FileWriteString(h, "minrun="    + (g_minRun ? "1" : "0") + "\n");
   FileWriteString(h, "showset="   + (g_showSet ? "1" : "0") + "\n");
   FileWriteString(h, "minnews="   + (g_minNews ? "1" : "0") + "\n");
   FileWriteString(h, "selldone="  + (g_sellDone ? "1" : "0") + "\n");
   FileWriteString(h, "buydone="   + (g_buyDone ? "1" : "0") + "\n");
   FileWriteString(h, "plns="      + IntegerToString(g_plLayersSell) + "\n");
   FileWriteString(h, "plnb="      + IntegerToString(g_plLayersBuy) + "\n");
   FileWriteString(h, "pllasts="   + DoubleToString(g_plLastSell, _Digits) + "\n");
   FileWriteString(h, "pllastb="   + DoubleToString(g_plLastBuy, _Digits) + "\n");
   FileWriteString(h, "plents="    + DoubleToString(g_plEntrySell, _Digits) + "\n");
   FileWriteString(h, "plentb="    + DoubleToString(g_plEntryBuy, _Digits) + "\n");
   FileWriteString(h, "tpss="      + (g_tpShiftSell ? "1" : "0") + "\n");
   FileWriteString(h, "tpsb="      + (g_tpShiftBuy ? "1" : "0") + "\n");
   FileWriteString(h, "clsell="    + DoubleToString(g_placedClSell, _Digits) + "\n");
   FileWriteString(h, "clbuy="     + DoubleToString(g_placedClBuy, _Digits) + "\n");
   FileWriteString(h, "sig="       + g_placedSig + "\n");
   FileClose(h);
  }

void LoadState()
  {
   if(MQLInfoInteger(MQL_TESTER))
      return;
   int h = FileOpen(StateFile(), FILE_READ | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE)
      return;
   while(!FileIsEnding(h))
     {
      string line = FileReadString(h);
      int p = StringFind(line, "=");
      if(p <= 0)
         continue;
      string k = StringSubstr(line, 0, p);
      string v = StringSubstr(line, p + 1);
      double d = StringToDouble(v);
      if(k == "auto")          g_autoOn = (v == "1");
      else if(k == "lotmode")  g_lotMode = (int)MathMax(0, MathMin(2, (int)d));
      else if(k == "lotfixed" && d > 0) g_lotFixed = d;
      else if(k == "risk" && d > 0)     g_riskPct = d;
      else if(k == "mpp" && d > 0)      g_moneyPip = d;
      else if(k == "layers")   g_layers = (int)MathMax(1, MathMin(MAX_LAYERS, (int)d));
      else if(k == "mult")     ParseMult(v);
      else if(k == "entry" && d > 0)    g_entryPct = d;
      else if(k == "tp" && d > 0)       g_tpPct = d;
      else if(k == "cl" && d >= 0)      g_clPct = d;
      else if(k == "sl" && d >= 0)      g_slPct = d;
      else if(k == "ceilman")  g_ceilManual = (v == "1");
      else if(k == "ceilpx")   g_ceilManualPx = d;
      else if(k == "floorman") g_floorManual = (v == "1");
      else if(k == "floorpx")  g_floorManualPx = d;
      else if(k == "unlock")   g_unlock = (v == "1");
      else if(k == "minmain")  g_minMain = (v == "1");
      else if(k == "minrun")   g_minRun = (v == "1");
      else if(k == "showset")  g_showSet = (v == "1");
      else if(k == "minnews")  g_minNews = (v == "1");
      else if(k == "selldone") g_sellDone = (v == "1");
      else if(k == "buydone")  g_buyDone = (v == "1");
      else if(k == "plns")     g_plLayersSell = (int)d;
      else if(k == "plnb")     g_plLayersBuy = (int)d;
      else if(k == "pllasts")  g_plLastSell = d;
      else if(k == "pllastb")  g_plLastBuy = d;
      else if(k == "plents")   g_plEntrySell = d;
      else if(k == "plentb")   g_plEntryBuy = d;
      else if(k == "tpss")     g_tpShiftSell = (v == "1");
      else if(k == "tpsb")     g_tpShiftBuy = (v == "1");
      else if(k == "clsell")   g_placedClSell = d;
      else if(k == "clbuy")    g_placedClBuy = d;
      else if(k == "sig")      g_placedSig = v;
     }
   FileClose(h);
   if(!PctValid(g_entryPct, g_tpPct))
     {
      g_entryPct = InpEntryZonePct;
      g_tpPct    = InpTPPct;
     }
  }

//--- tandai layer yang masih punya pending order (setelah EA dimuat ulang)
void RebuildPlacedFromOrders()
  {
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol || OrderGetInteger(ORDER_MAGIC) != InpMagic)
         continue;
      string c = OrderGetString(ORDER_COMMENT);
      string ps = InpComment + " S", pb = InpComment + " B";
      if(StringFind(c, ps) == 0)
        {
         int n = (int)StringToInteger(StringSubstr(c, StringLen(ps))) - 1;
         if(n >= 0 && n < MAX_LAYERS)
            g_sellPlaced[n] = true;
        }
      else
         if(StringFind(c, pb) == 0)
           {
            int n = (int)StringToInteger(StringSubstr(c, StringLen(pb))) - 1;
            if(n >= 0 && n < MAX_LAYERS)
               g_buyPlaced[n] = true;
           }
     }
  }

bool PctValid(const double entry, const double tp)
  {
   return (entry > 0 && entry < 50 && tp > entry && tp < 100.0 - entry);
  }

//+------------------------------------------------------------------+
//| Gambar zona & garis di chart                                     |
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
               const int width, const string label, const datetime tLabel, const bool movable = false)
  {
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_HLINE, 0, 0, price);
   ObjectSetDouble(0, name, OBJPROP_PRICE, price);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, movable);
   ObjectSetInteger(0, name, OBJPROP_SELECTED, movable);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, !movable);
   ObjectSetString(0, name, OBJPROP_TOOLTIP, label + " " + P(price));
   string tn = name + "_T";
   if(label == "")
     {
      ObjectDelete(0, tn);
      return;
     }
   if(ObjectFind(0, tn) < 0)
      ObjectCreate(0, tn, OBJ_TEXT, 0, tLabel, price);
   ObjectSetInteger(0, tn, OBJPROP_TIME, 0, tLabel);
   ObjectSetDouble(0, tn, OBJPROP_PRICE, 0, price);
   ObjectSetString(0, tn, OBJPROP_TEXT, label + "  " + P(price));
   ObjectSetInteger(0, tn, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, tn, OBJPROP_FONTSIZE, 8);
   ObjectSetString(0, tn, OBJPROP_FONT, "Arial Bold");
   ObjectSetInteger(0, tn, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
   ObjectSetInteger(0, tn, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, tn, OBJPROP_HIDDEN, true);
  }

void DeleteLevel(const string name)
  {
   ObjectDelete(0, name);
   ObjectDelete(0, name + "_T");
  }

void DrawChart(const bool force)
  {
   if(!InpDraw)
      return;
   string sig = MakeSig() + (g_lvBasic ? "B" : "-") + (g_unlock ? "U" : "L") +
                IntegerToString((long)g_sup.tForm) + IntegerToString((long)g_dem.tForm);
   if(!force && !g_newBar && sig == g_drawSig)
      return;
   g_drawSig = sig;

   int      ps     = PeriodSeconds(_Period);
   datetime tNow   = iTime(_Symbol, _Period, 0);
   datetime tRight = tNow + ps * 20;
   datetime tLabel = tNow + ps * 3;

   if(g_sup.valid)
      DrawRect(OBJ_PFX + "SUP", g_sup.tStart, g_sup.hi, tRight, g_sup.lo, InpSupplyColor);
   else
      ObjectDelete(0, OBJ_PFX + "SUP");
   if(g_dem.valid)
      DrawRect(OBJ_PFX + "DEM", g_dem.tStart, g_dem.hi, tRight, g_dem.lo, InpDemandColor);
   else
      ObjectDelete(0, OBJ_PFX + "DEM");

   if(g_haveCeil)
      DrawLevel(OBJ_PFX + "CEIL", g_ceiling, InpCeilingColor, STYLE_SOLID, 2,
                "Ceiling" + (g_ceilManual ? " (M)" : ""), tLabel, g_unlock);
   else
      DeleteLevel(OBJ_PFX + "CEIL");
   if(g_haveFloor)
      DrawLevel(OBJ_PFX + "FLR", g_floor, InpFloorColor, STYLE_SOLID, 2,
                "Floor" + (g_floorManual ? " (M)" : ""), tLabel, g_unlock);
   else
      DeleteLevel(OBJ_PFX + "FLR");

   string lv[] = {"SLS", "CLS", "ASEL", "TP", "ABUY", "CLB", "SLB"};
   if(!g_lvBasic)
     {
      for(int i = 0; i < ArraySize(lv); i++)
         DeleteLevel(OBJ_PFX + lv[i]);
      for(int i = 0; i < MAX_LAYERS; i++)
        {
         DeleteLevel(OBJ_PFX + "LS" + IntegerToString(i));
         DeleteLevel(OBJ_PFX + "LB" + IntegerToString(i));
        }
      ChartRedraw();
      return;
     }

   bool clIsSL = (InpCLMode == CL_AS_SL);
   if(clIsSL)
     {
      DeleteLevel(OBJ_PFX + "SLS");
      DeleteLevel(OBJ_PFX + "SLB");
     }
   else
     {
      DrawLevel(OBJ_PFX + "SLS", g_slSell, InpSLColor, STYLE_DASH, 1, "Stoploss", tLabel);
      DrawLevel(OBJ_PFX + "SLB", g_slBuy,  InpSLColor, STYLE_DASH, 1, "Stoploss", tLabel);
     }
   DrawLevel(OBJ_PFX + "CLS",  g_clSell,   InpCLColor,       STYLE_DOT,   1, "CL",         tLabel);
   DrawLevel(OBJ_PFX + "ASEL", g_areaSell, InpAreaSellColor, STYLE_SOLID, 1, "Entry Sell", tLabel);
   DrawLevel(OBJ_PFX + "TP",   g_tp,       InpTPColor,       STYLE_DASH,  1, "TP",         tLabel);
   DrawLevel(OBJ_PFX + "ABUY", g_areaBuy,  InpAreaBuyColor,  STYLE_SOLID, 1, "Entry Buy",  tLabel);
   DrawLevel(OBJ_PFX + "CLB",  g_clBuy,    InpCLColor,       STYLE_DOT,   1, "CL",         tLabel);

   for(int i = 0; i < MAX_LAYERS; i++)
     {
      string ns = OBJ_PFX + "LS" + IntegerToString(i);
      string nb = OBJ_PFX + "LB" + IntegerToString(i);
      if(i < g_layers)
        {
         DrawLevel(ns, g_sellPx[i], InpLayerColor, STYLE_DOT, 1, "", tLabel);
         DrawLevel(nb, g_buyPx[i],  InpLayerColor, STYLE_DOT, 1, "", tLabel);
        }
      else
        {
         DeleteLevel(ns);
         DeleteLevel(nb);
        }
     }
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Panel: helper objek                                              |
//+------------------------------------------------------------------+
int S(const int v) { return (int)MathRound(v * g_sc); }
int FS(const int size) { return (int)MathMax(6, MathRound(size * InpPanelScale)); }

void ObjBase(const string n)
  {
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, n, OBJPROP_BACK, false);
   ObjectSetInteger(0, n, OBJPROP_ZORDER, 100);
  }

void UIRect(const string id, const int x, const int y, const int w, const int h, const color bg, const color bd)
  {
   string n = PNL_PFX + id;
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjBase(n);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, S(x));
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, S(y));
   ObjectSetInteger(0, n, OBJPROP_XSIZE, S(w));
   ObjectSetInteger(0, n, OBJPROP_YSIZE, S(h));
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, n, OBJPROP_COLOR, bd);
   ObjectSetInteger(0, n, OBJPROP_WIDTH, 1);
  }

void UILabel(const string id, const int x, const int y, const string text, const color clr, const int size,
             const string font = "Arial Bold", const ENUM_ANCHOR_POINT anchor = ANCHOR_LEFT_UPPER)
  {
   string n = PNL_PFX + id;
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   ObjBase(n);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, S(x));
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, S(y));
   ObjectSetInteger(0, n, OBJPROP_ANCHOR, anchor);
   ObjectSetString(0, n, OBJPROP_TEXT, text);
   ObjectSetString(0, n, OBJPROP_FONT, font);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, FS(size));
   ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
  }

void UIButton(const string id, const int x, const int y, const int w, const int h, const string text,
              const color bg, const color fg, const int size, const string font = "Arial Bold")
  {
   string n = PNL_PFX + id;
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
   ObjBase(n);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, S(x));
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, S(y));
   ObjectSetInteger(0, n, OBJPROP_XSIZE, S(w));
   ObjectSetInteger(0, n, OBJPROP_YSIZE, S(h));
   ObjectSetString(0, n, OBJPROP_TEXT, text);
   ObjectSetString(0, n, OBJPROP_FONT, font);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, FS(size));
   ObjectSetInteger(0, n, OBJPROP_COLOR, fg);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_STATE, false);
  }

void UIEdit(const string id, const int x, const int y, const int w, const int h, const string text,
            const color bg, const color fg, const bool readonly, const int size = 10)
  {
   string n = PNL_PFX + id;
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_EDIT, 0, 0, 0);
   ObjBase(n);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, S(x));
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, S(y));
   ObjectSetInteger(0, n, OBJPROP_XSIZE, S(w));
   ObjectSetInteger(0, n, OBJPROP_YSIZE, S(h));
   ObjectSetString(0, n, OBJPROP_TEXT, text);
   ObjectSetString(0, n, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, FS(size));
   ObjectSetInteger(0, n, OBJPROP_COLOR, fg);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, readonly ? bg : C'90,100,130');
   ObjectSetInteger(0, n, OBJPROP_ALIGN, ALIGN_RIGHT);
   ObjectSetInteger(0, n, OBJPROP_READONLY, readonly);
  }

void SetText(const string id, const string text)
  {
   string n = PNL_PFX + id;
   if(ObjectFind(0, n) < 0)
      return;
   if(ObjectGetString(0, n, OBJPROP_TEXT) != text)
      ObjectSetString(0, n, OBJPROP_TEXT, text);
  }

void SetColor(const string id, const color fg, const color bg = clrNONE)
  {
   string n = PNL_PFX + id;
   if(ObjectFind(0, n) < 0)
      return;
   ObjectSetInteger(0, n, OBJPROP_COLOR, fg);
   if(bg != clrNONE)
     {
      ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
      ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, bg);
     }
  }

void SetY(const string id, const int y)
  {
   string n = PNL_PFX + id;
   if(ObjectFind(0, n) >= 0)
      ObjectSetInteger(0, n, OBJPROP_YDISTANCE, S(y));
  }

void SetH(const string id, const int h)
  {
   string n = PNL_PFX + id;
   if(ObjectFind(0, n) >= 0)
      ObjectSetInteger(0, n, OBJPROP_YSIZE, S(h));
  }

//+------------------------------------------------------------------+
//| Panel: susun objek                                               |
//+------------------------------------------------------------------+
string LotCaption()
  {
   if(g_lotMode == LOT_RISK)
      return "Risk %";
   if(g_lotMode == LOT_PIPS)
      return "$ / Pip";
   return "Lot";
  }

string LotValueStr()
  {
   if(g_lotMode == LOT_RISK)
      return DoubleToString(g_riskPct, 2);
   if(g_lotMode == LOT_PIPS)
      return DoubleToString(g_moneyPip, 2);
   return DoubleToString(g_lotFixed, LotDigits());
  }

void BuildPanel()
  {
   ObjectsDeleteAll(0, PNL_PFX);
   if(!InpShowPanel)
      return;

   int x = InpPanelX, y = InpPanelY, W = PW;

   //--- header
   UIRect("HDR", x, y, W, 30, C_HDR, C_HDR);
   UIRect("HLN", x, y + 30, W, 2, C_LINE, C_LINE);
   UIButton("AUTO", x + 8, y + 5, 88, 20, "", C_TABON, clrWhite, 8);
   UILabel("TIT", x + 104, y + 8, "SD ZONE EA", C_DIM, 9);
   UILabel("TMR", x + W - 108, y + 7, "", C_RED, 10, "Arial Bold", ANCHOR_RIGHT_UPPER);
   UIButton("HELP", x + W - 100, y + 5, 46, 20, "Help", C'40,60,120', clrWhite, 8);
   UIButton("MIN", x + W - 48, y + 5, 40, 20, g_minMain ? "+" : "-", C_HDR, clrWhite, 12);

   int cy = y + 32;
   if(!g_minMain)
     {
      int hTop = 100, hSet = g_showSet ? 36 : 0, hBox = 236, hBot = 34 + 34 + 36 + 46;
      UIRect("BG", x, cy, W, hTop + hSet + hBox + hBot, C_BG, C_BG);
      UIRect("SEC1", x, cy, W, hTop, C_SEC, C_SEC);

      //--- baris 1: mode lot + layer
      UIButton("T_RISK", x + 8,   cy + 8, 66, 24, "% RISK", C_TABOFF, C_DIM, 9);
      UIButton("T_PIPS", x + 76,  cy + 8, 66, 24, "PIPS",   C_TABOFF, C_DIM, 9);
      UIButton("T_FIX",  x + 144, cy + 8, 66, 24, "FIXED",  C_TABOFF, C_DIM, 9);
      UILabel("L_LAY", x + 222, cy + 13, "LAYERS :", C_DIM, 9);
      UIButton("LAY_DN", x + 292, cy + 8, 22, 24, SYM_DN(), C_EDITBG, C_TXT, 8);
      UIEdit("LAY_ED", x + 316, cy + 8, 80, 24, IntegerToString(g_layers), C_EDITBG, clrWhite, false);
      UIButton("LAY_UP", x + 398, cy + 8, 24, 24, SYM_UP(), C_EDITBG, C_TXT, 8);

      //--- baris 2: nilai lot
      UILabel("L_LOT", x + 10, cy + 45, LotCaption(), C_DIM, 9);
      UIButton("LOT_DN", x + 96, cy + 40, 22, 24, SYM_DN(), C_EDITBG, C_TXT, 8);
      UIEdit("LOT_ED", x + 120, cy + 40, 78, 24, LotValueStr(), C_EDITBG, clrWhite, false);
      UIButton("LOT_UP", x + 200, cy + 40, 22, 24, SYM_UP(), C_EDITBG, C_TXT, 8);
      UILabel("INFO1", x + 232, cy + 45, "", C_GREEN, 9);

      //--- baris 3: pengali per layer
      UILabel("L_MULT", x + 10, cy + 75, "Mult/Layer :", C_DIM, 9);
      UIEdit("MULT_ED", x + 96, cy + 70, 126, 24, g_multStr, C_EDITBG, clrWhite, false);
      UILabel("INFO2", x + 232, cy + 75, "", C_GREEN, 9);
      cy += hTop;

      //--- baris pengaturan (tombol gear)
      if(g_showSet)
        {
         UIRect("SETBG", x, cy, W, hSet, C'26,30,50', C'26,30,50');
         UILabel("L_EN", x + 10,  cy + 11, "Entry %", C_DIM, 8);
         UIEdit("E_EN",  x + 60,  cy + 6, 44, 24, FmtNum(g_entryPct), C_EDITBG, clrWhite, false, 9);
         UILabel("L_TP", x + 114, cy + 11, "TP %", C_DIM, 8);
         UIEdit("E_TP",  x + 146, cy + 6, 44, 24, FmtNum(g_tpPct), C_EDITBG, clrWhite, false, 9);
         UILabel("L_CL", x + 200, cy + 11, "CL %", C_DIM, 8);
         UIEdit("E_CL",  x + 232, cy + 6, 44, 24, FmtNum(g_clPct), C_EDITBG, clrWhite, false, 9);
         UILabel("L_SL", x + 286, cy + 11, "SL %", C_DIM, 8);
         UIEdit("E_SL",  x + 318, cy + 6, 44, 24, FmtNum(g_slPct), C_EDITBG, clrWhite, false, 9);
         cy += hSet;
        }

      //--- kotak BUY LIMIT & SELL LIMIT
      string rowsB[] = {"Floor", "Entry", "Cut Loss", "Stoploss", "TP"};
      string rowsS[] = {"Ceiling", "Entry", "Cut Loss", "Stoploss", "TP"};
      for(int s = 0; s < 2; s++)
        {
         bool   buy = (s == 0);
         string pf  = buy ? "B" : "S";
         int    bx  = buy ? x + 6 : x + 217;
         color  ac  = buy ? C_GREEN : C_RED;
         color  bg  = buy ? C'12,32,22' : C'38,14,18';
         color  eb  = buy ? C'16,52,30' : C'60,18,24';
         UIRect(pf + "BOX", bx, cy + 6, 207, hBox - 10, bg, buy ? C'30,90,50' : C'110,30,40');
         UIRect(pf + "TOP", bx, cy + 6, 207, 3, ac, ac);
         UILabel(pf + "TIT", bx + 10, cy + 16, (buy ? SYM_UP() : SYM_DN()) + "  " + (buy ? "BUY LIMIT" : "SELL LIMIT"), ac, 10);
         for(int k = 0; k < 5; k++)
           {
            int ry = cy + 44 + k * 30;
            UILabel(pf + "L" + IntegerToString(k), bx + 8, ry + 4, buy ? rowsB[k] : rowsS[k], k == 0 ? ac : C_DIM, 9, "Arial");
            if(k == 0)
              {
               UIEdit(pf + "E0", bx + 76, ry, 98, 24, "", eb, clrWhite, false);
               UIButton(pf + "MODE", bx + 177, ry, 24, 24, "A", C'50,60,90', clrWhite, 8);
              }
            else
               UIEdit(pf + "E" + IntegerToString(k), bx + 76, ry, 125, 24, "", eb, C_TXT, true);
           }
         UIButton(pf + "BTN", bx + 76, cy + 44 + 5 * 30 + 2, 125, 28,
                  (buy ? SYM_UP() : SYM_DN()) + "  " + (buy ? "BUY LIMIT" : "SELL LIMIT"), ac, clrWhite, 10);
        }
      cy += hBox;

      //--- tombol bawah
      UIButton("CLOSE",  x + 6,   cy, 382, 28, "CLOSE ALL POSITIONS [0]", C'70,28,34', C'230,150,150', 10);
      UIButton("GEAR",   x + 392, cy, 32, 28, "SET", C'200,120,40', clrWhite, 7);
      cy += 34;
      UIButton("DELALL", x + 6, cy, 418, 28, "DELETE PENDING ORDERS [0]", C'30,50,150', clrWhite, 10);
      cy += 34;
      UIButton("DELB",   x + 6,   cy, 207, 28, "DELETE PO BUY [0]",  C'50,130,70', clrWhite, 10);
      UIButton("DELS",   x + 217, cy, 207, 28, "DELETE PO SELL [0]", C'190,60,60', clrWhite, 10);
      cy += 36;
      UIButton("CHK", x + 10, cy, 20, 20, "", C_EDITBG, C_GREEN, 11, "Wingdings");
      UILabel("L_CHK", x + 36, cy + 3, "Unlock Lines", C_TXT, 9);
      UILabel("STAT", x + 150, cy + 4, "", C_DIM, 8, "Arial");
      UILabel("STAT2", x + 10, cy + 26, "", C_DIM, 8, "Arial");
      cy += 46;
     }

   //--- Running Trades
   g_runY = cy + 6;
   UIRect("RHDR", x, g_runY, W, 28, C_HDR, C_LINE);
   UILabel("RTIT", x + 10, g_runY + 7, SYM_DOT() + "  RUNNING TRADES", C_TXT, 9);
   UIButton("RMIN", x + W - 48, g_runY + 4, 40, 20, g_minRun ? "+" : "-", C_HDR, clrWhite, 12);
   if(!g_minRun)
     {
      int rows = (int)MathMax(1, MathMin(30, InpRunMaxRows)) + 1;
      UIRect("RBODY", x, g_runY + 28, W, 40, C_BG, C_BG);
      UILabel("RNONE", x + W / 2, g_runY + 40, "No Running Trade", C_DIM, 9, "Arial Bold", ANCHOR_UPPER);
      for(int i = 0; i < rows; i++)
        {
         UILabel("RL" + IntegerToString(i), x + 12, g_runY + 36 + i * 20, "", C_TXT, 9, "Arial");
         UILabel("RR" + IntegerToString(i), x + W - 12, g_runY + 36 + i * 20, "", C_TXT, 9, "Arial Bold", ANCHOR_RIGHT_UPPER);
        }
     }

   //--- Events High Impact (posisi Y diatur oleh LayoutNews)
   UIRect("NHDR", x, 0, W, 28, C_HDR, C_LINE);
   UILabel("NTIT", x + 10, 0, SYM_DOT() + "  EVENTS HIGH IMPACT", C_TXT, 9);
   UILabel("NTZ", x + W - 56, 0, "Zona Waktu: " + InpNewsTZLabel, C'90,140,220', 8, "Arial Bold", ANCHOR_RIGHT_UPPER);
   UIButton("NMIN", x + W - 48, 0, 40, 20, g_minNews ? "+" : "-", C_HDR, clrWhite, 12);
   if(!g_minNews)
     {
      int nrows = (int)MathMax(1, MathMin(20, InpNewsMaxRows));
      UIRect("NBODY", x, 0, W, 40, C_BG, C_BG);
      UILabel("NST", x + 12, 0, "", C_DIM, 8);
      for(int i = 0; i < nrows; i++)
         UILabel("NL" + IntegerToString(i), x + 12, 0, "", C_TXT, 8, "Arial");
     }
   g_lastNewsY = -1;

   //--- Help
   if(g_showHelp)
     {
      string h[] =
        {
         "PANDUAN SINGKAT",
         "AUTO ON/OFF : EA memasang pending order otomatis",
         "% RISK : total risiko semua layer sampai Stoploss (% balance)",
         "PIPS   : nilai $ per pip untuk layer dengan pengali 1",
         "FIXED  : lot untuk layer dengan pengali 1",
         "LAYERS : jumlah layer per sisi (1-20)",
         "Mult/Layer : pengali lot tiap layer, contoh 1,1,1,2,2,3,3",
         "Floor / Ceiling : ketik harga = manual (M)",
         "Tombol A/M : kembali ke Auto (harga dari zona)",
         "BUY / SELL LIMIT : pasang semua layer secara manual",
         "CLOSE ALL : tutup semua posisi EA",
         "DELETE PO : hapus pending order (semua / Buy / Sell)",
         "Unlock Lines : garis Ceiling/Floor bisa digeser di chart",
         "SET : atur Entry %, TP %, CL %, SL %",
         "Layer > " + IntegerToString(InpTPShiftMinLayers) + " & layer terakhir terisi: TP pindah ke garis Entry",
         "EVENTS : berita high impact (waktu " + InpNewsTZLabel + "), AUTO berhenti",
         "         " + IntegerToString(InpNewsBeforeMin) + " mnt sebelum s/d " + IntegerToString(InpNewsAfterMin) + " mnt sesudah berita",
         "Tombol - : minimize panel"
        };
      int hx = x + W + 6, n = ArraySize(h);
      UIRect("HLPBG", hx, y, 360, 16 + n * 18, C_HDR, C_LINE);
      for(int i = 0; i < n; i++)
         UILabel("HLP" + IntegerToString(i), hx + 10, y + 8 + i * 18, h[i], i == 0 ? C_RED : C_TXT, 8, i == 0 ? "Arial Bold" : "Arial");
     }

   g_txtFloor = g_txtCeil = "~";
   UpdatePanel("", true);
   UpdateNews();
   UpdateTimer();
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Panel: perbarui isi                                              |
//+------------------------------------------------------------------+
void UpdateTimer()
  {
   if(!InpShowPanel)
      return;
   int  ps   = PeriodSeconds(_Period);
   long left = (long)(iTime(_Symbol, _Period, 0) + ps) - (long)TimeTradeServer();
   if(left < 0)
      left = 0;
   string tf = StringSubstr(EnumToString(_Period), 7);
   string t;
   if(left >= 3600)
      t = StringFormat("%s %s %02d:%02d:%02d", tf, SYM_MID(), (int)(left / 3600), (int)((left % 3600) / 60), (int)(left % 60));
   else
      t = StringFormat("%s %s %02d:%02d", tf, SYM_MID(), (int)(left / 60), (int)(left % 60));
   SetText("TMR", t);
  }

void LayoutNews(const int ny)
  {
   SetY("NHDR", ny);
   SetY("NTIT", ny + 7);
   SetY("NTZ", ny + 8);
   SetY("NMIN", ny + 4);
   SetY("NBODY", ny + 28);
   SetY("NST", ny + 34);
   for(int i = 0; i < 20; i++)
      SetY("NL" + IntegerToString(i), ny + 54 + i * 18);
  }

void PlaceNewsBelow(const int yEnd)
  {
   int ny = yEnd + 6;
   if(ny != g_lastNewsY)
     {
      LayoutNews(ny);
      g_lastNewsY = ny;
     }
  }

void UpdateNews()
  {
   if(!InpShowPanel || g_minNews)
      return;
   int maxRows = (int)MathMax(1, MathMin(20, InpNewsMaxRows));

   string st;
   color  sc;
   if(!g_calOK)
     { st = g_calMsg; sc = C_DIM; }
   else
      if(!InpUseNewsFilter)
        { st = "Filter berita: OFF"; sc = C_DIM; }
      else
         if(g_newsBlocked)
           { st = "AUTO BERHENTI karena berita s/d " + FmtHM(g_newsEnd) + " " + InpNewsTZLabel; sc = C_RED; }
         else
           {
            st = StringFormat("Filter berita ON: %d mnt sebelum / %d mnt sesudah", InpNewsBeforeMin, InpNewsAfterMin);
            sc = C_GREEN;
           }
   SetText("NST", st);
   SetColor("NST", sc);

   datetime now = TimeTradeServer();
   int shown = 0;
   for(int i = 0; i < ArraySize(g_news) && shown < maxRows; i++)
     {
      datetime en = g_news[i].t + InpNewsAfterMin * 60;
      if(en < now)
         continue;
      string nm = g_news[i].name;
      if(StringLen(nm) > 36)
         nm = StringSubstr(nm, 0, 35) + ".";
      color c = g_news[i].high ? C_TXT : C'200,180,110';
      if(now >= g_news[i].t - InpNewsBeforeMin * 60)
         c = C_RED;                                   // sedang dalam jendela berita
      else
         if(g_news[i].t - now <= 7200)
            c = clrOrange;                            // kurang dari 2 jam lagi
      string id = IntegerToString(shown);
      SetText("NL" + id, FmtDayHM(g_news[i].t) + "  " + InpNewsCurrency + "  " + nm);
      SetColor("NL" + id, c);
      shown++;
     }
   if(shown == 0 && g_calOK)
     {
      SetText("NL0", "Tidak ada berita dalam " + IntegerToString(InpNewsLookaheadHours) + " jam ke depan");
      SetColor("NL0", C_DIM);
      shown = 1;
     }
   for(int i = shown; i < maxRows; i++)
      SetText("NL" + IntegerToString(i), "");
   SetH("NBODY", 26 + shown * 18 + 6);
  }

void UpdateRunning()
  {
   if(!InpShowPanel)
      return;
   if(g_minRun)
     {
      PlaceNewsBelow(g_runY + 28);
      return;
     }
   int x = InpPanelX, W = PW;
   int maxRows = (int)MathMax(1, MathMin(30, InpRunMaxRows));
   int cnt = 0, shown = 0;
   double totLot = 0, totPL = 0;

   for(int i = 0; i < maxRows + 1; i++)
     {
      SetText("RL" + IntegerToString(i), "");
      SetText("RR" + IntegerToString(i), "");
     }

   for(int i = 0; i < PositionsTotal(); i++)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic)
         continue;
      bool   isSell = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_SELL);
      double vol    = PositionGetDouble(POSITION_VOLUME);
      double pl     = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      cnt++;
      totLot += vol;
      totPL  += pl;
      if(shown < maxRows)
        {
         string id = IntegerToString(shown);
         SetText("RL" + id, StringFormat("#%d  %s  %s lot  @ %s", cnt, (isSell ? "SELL" : "BUY"),
                                         DoubleToString(vol, LotDigits()), P(PositionGetDouble(POSITION_PRICE_OPEN))));
         SetColor("RL" + id, isSell ? C_RED : C_GREEN);
         SetText("RR" + id, (pl >= 0 ? "+" : "") + DoubleToString(pl, 2));
         SetColor("RR" + id, pl >= 0 ? C_GREEN : C_RED);
         shown++;
        }
     }

   SetText("RNONE", cnt == 0 ? "No Running Trade" : "");
   int lines = 1;
   if(cnt > 0)
     {
      string id = IntegerToString(shown);
      string more = (cnt > shown) ? StringFormat("  (+%d lainnya)", cnt - shown) : "";
      SetText("RL" + id, StringFormat("TOTAL  %d posisi  %s lot%s", cnt, DoubleToString(totLot, 2), more));
      SetColor("RL" + id, clrWhite);
      SetText("RR" + id, (totPL >= 0 ? "+" : "") + DoubleToString(totPL, 2) + " " + AccountInfoString(ACCOUNT_CURRENCY));
      SetColor("RR" + id, totPL >= 0 ? C_GREEN : C_RED);
      lines = shown + 1;
     }
   SetH("RBODY", lines * 20 + 16);
   PlaceNewsBelow(g_runY + 28 + lines * 20 + 16);
  }

void UpdatePanel(const string why, const bool edits = false)
  {
   if(!InpShowPanel)
      return;
   int posS, posB, penS, penB;
   CountOrders(posS, posB, penS, penB);

   //--- header
   SetText("AUTO", g_autoOn ? SYM_DOT() + " AUTO ON" : SYM_DOT() + " AUTO OFF");
   SetColor("AUTO", clrWhite, g_autoOn ? C_TABON : C'80,80,95');

   if(!g_minMain)
     {
      //--- tab mode lot
      SetColor("T_RISK", g_lotMode == LOT_RISK  ? clrWhite : C_DIM, g_lotMode == LOT_RISK  ? C_TABON : C_TABOFF);
      SetColor("T_PIPS", g_lotMode == LOT_PIPS  ? clrWhite : C_DIM, g_lotMode == LOT_PIPS  ? C_TABON : C_TABOFF);
      SetColor("T_FIX",  g_lotMode == LOT_FIXED ? clrWhite : C_DIM, g_lotMode == LOT_FIXED ? C_TABON : C_TABOFF);
      SetText("L_LOT", LotCaption());
      if(edits)   // kolom isian hanya diperbarui setelah aksi pengguna (agar tidak menimpa ketikan)
        {
         SetText("LAY_ED", IntegerToString(g_layers));
         SetText("LOT_ED", LotValueStr());
         SetText("MULT_ED", g_multStr);
        }

      if(g_lotsOk)
        {
         double mn = DBL_MAX, mx = 0, sumS = 0, sumB = 0;
         for(int i = 0; i < g_layers; i++)
           {
            mn = MathMin(mn, MathMin(g_sellLot[i], g_buyLot[i]));
            mx = MathMax(mx, MathMax(g_sellLot[i], g_buyLot[i]));
            sumS += g_sellLot[i];
            sumB += g_buyLot[i];
           }
         int ld = LotDigits();
         SetText("INFO1", DoubleToString(mn, ld) + " ~ " + DoubleToString(mx, ld) + " lot / layer");
         SetText("INFO2", "Total: " + DoubleToString(MathMax(sumS, sumB), ld) + " lot" + (g_lotWarn ? "  (min lot!)" : ""));
         SetColor("INFO2", g_lotWarn ? clrOrange : C_GREEN);
        }
      else
        {
         SetText("INFO1", "- lot / layer");
         SetText("INFO2", "Total: - (butuh Floor & Ceiling)");
         SetColor("INFO2", C_DIM);
        }

      if(g_showSet && edits)
        {
         SetText("E_EN", FmtNum(g_entryPct));
         SetText("E_TP", FmtNum(g_tpPct));
         SetText("E_CL", FmtNum(g_clPct));
         SetText("E_SL", FmtNum(g_slPct));
        }

      //--- kotak harga
      string tf = g_haveFloor ? P(g_floor) : "";
      string tc = g_haveCeil ? P(g_ceiling) : "";
      if(edits || tf != g_txtFloor)
        { SetText("BE0", tf); g_txtFloor = tf; }
      if(edits || tc != g_txtCeil)
        { SetText("SE0", tc); g_txtCeil = tc; }
      SetText("BMODE", g_floorManual ? "M" : "A");
      SetText("SMODE", g_ceilManual ? "M" : "A");
      SetColor("BMODE", clrWhite, g_floorManual ? C'200,120,40' : C'50,60,90');
      SetColor("SMODE", clrWhite, g_ceilManual ? C'200,120,40' : C'50,60,90');
      bool clIsSL = (InpCLMode == CL_AS_SL);
      SetText("BE1", g_lvBasic ? P(g_areaBuy) : "-");
      SetText("BE2", g_lvBasic ? P(g_clBuy) : "-");
      SetText("BE3", g_lvBasic ? (clIsSL ? "= CL" : P(g_slBuy)) : "-");
      SetText("BE4", g_lvBasic ? P(g_tp) : "-");
      SetText("SE1", g_lvBasic ? P(g_areaSell) : "-");
      SetText("SE2", g_lvBasic ? P(g_clSell) : "-");
      SetText("SE3", g_lvBasic ? (clIsSL ? "= CL" : P(g_slSell)) : "-");
      SetText("SE4", g_lvBasic ? P(g_tp) : "-");

      //--- tombol dengan jumlah
      SetText("CLOSE",  StringFormat("CLOSE ALL POSITIONS [%d]", posS + posB));
      SetColor("CLOSE", (posS + posB) > 0 ? clrWhite : C'150,100,100', (posS + posB) > 0 ? C'170,40,50' : C'70,28,34');
      SetText("DELALL", StringFormat("DELETE PENDING ORDERS [%d]", penS + penB));
      SetText("DELB",   StringFormat("DELETE PO BUY [%d]", penB));
      SetText("DELS",   StringFormat("DELETE PO SELL [%d]", penS));
      SetText("CHK", g_unlock ? CharToString((uchar)252) : "");

      string st = (why != "") ? why : g_status;
      if(!g_autoOn)
         st = "AUTO OFF | " + st;
      if(g_tpShiftSell)
         st = "TP Sell -> Entry " + P(g_plEntrySell) + " | " + st;
      if(g_tpShiftBuy)
         st = "TP Buy -> Entry " + P(g_plEntryBuy) + " | " + st;
      SetText("STAT", st);
      double spread = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double gap = (g_lvBasic && g_layers > 1) ? g_range * g_entryPct / 100.0 * InpLayerCoverPct / 100.0 / (g_layers - 1) : 0;
      SetText("STAT2", "Range " + (g_lvBasic ? P(g_range) : "-") +
              " | Jarak layer " + (gap > 0 ? P(gap) : "-") +
              " | Spread " + P(spread) +
              " | CL: " + (InpCLMode == CL_CANDLE_CLOSE ? "candle close" : (InpCLMode == CL_TOUCH ? "sentuh" : "SL broker")));
     }
   UpdateRunning();
  }

//+------------------------------------------------------------------+
//| Panel: input pengguna                                            |
//+------------------------------------------------------------------+
void StepLot(const int dir)
  {
   if(g_lotMode == LOT_FIXED)
     {
      double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
      double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      if(step <= 0)
         step = 0.01;
      g_lotFixed = NormalizeDouble(MathMax(vmin, g_lotFixed + dir * step), LotDigits());
     }
   else
      if(g_lotMode == LOT_RISK)
         g_riskPct = NormalizeDouble(MathMax(0.1, g_riskPct + dir * 0.1), 2);
      else
         g_moneyPip = NormalizeDouble(MathMax(0.01, g_moneyPip + dir * 0.1), 2);
  }

void ToggleManual(const int side)
  {
   if(side > 0)
     {
      if(g_floorManual)
         g_floorManual = false;
      else
        {
         g_floorManual   = true;
         g_floorManualPx = g_floor;
        }
     }
   else
     {
      if(g_ceilManual)
         g_ceilManual = false;
      else
        {
         g_ceilManual   = true;
         g_ceilManualPx = g_ceiling;
        }
     }
  }

void AfterChange(const bool rebuild)
  {
   ComputeLevels();
   SaveState();
   if(rebuild)
      BuildPanel();
   else
      UpdatePanel("", true);
   DrawChart(true);
   ChartRedraw();
  }

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id == CHARTEVENT_OBJECT_CLICK)
     {
      if(StringFind(sparam, PNL_PFX) != 0)
         return;
      string n = StringSubstr(sparam, StringLen(PNL_PFX));
      if(ObjectGetInteger(0, sparam, OBJPROP_TYPE) == OBJ_BUTTON)
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);

      bool rebuild = false;
      if(n == "AUTO")
        {
         g_autoOn = !g_autoOn;
         Print(g_autoOn ? "AUTO ON" : "AUTO OFF (pending yang sudah ada tidak dihapus)");
        }
      else if(n == "MIN")    { g_minMain  = !g_minMain;  rebuild = true; }
      else if(n == "RMIN")   { g_minRun   = !g_minRun;   rebuild = true; }
      else if(n == "NMIN")   { g_minNews  = !g_minNews;  rebuild = true; }
      else if(n == "HELP")   { g_showHelp = !g_showHelp; rebuild = true; }
      else if(n == "GEAR")   { g_showSet  = !g_showSet;  rebuild = true; }
      else if(n == "T_RISK") g_lotMode = LOT_RISK;
      else if(n == "T_PIPS") g_lotMode = LOT_PIPS;
      else if(n == "T_FIX")  g_lotMode = LOT_FIXED;
      else if(n == "LAY_DN") g_layers = (int)MathMax(1, g_layers - 1);
      else if(n == "LAY_UP") g_layers = (int)MathMin(MAX_LAYERS, g_layers + 1);
      else if(n == "LOT_DN") StepLot(-1);
      else if(n == "LOT_UP") StepLot(+1);
      else if(n == "BMODE")  ToggleManual(+1);
      else if(n == "SMODE")  ToggleManual(-1);
      else if(n == "BBTN")   ManualPlace(+1);
      else if(n == "SBTN")   ManualPlace(-1);
      else if(n == "CLOSE")  ClosePositions(0);
      else if(n == "DELALL") { DeletePendings(0);  MarkSideDone(-1); MarkSideDone(+1); }
      else if(n == "DELB")   { DeletePendings(+1); MarkSideDone(+1); }
      else if(n == "DELS")   { DeletePendings(-1); MarkSideDone(-1); }
      else if(n == "CHK" || n == "L_CHK") g_unlock = !g_unlock;
      else
         return;
      AfterChange(rebuild);
     }
   else
      if(id == CHARTEVENT_OBJECT_ENDEDIT)
        {
         if(StringFind(sparam, PNL_PFX) != 0)
            return;
         string n = StringSubstr(sparam, StringLen(PNL_PFX));
         string t = ObjectGetString(0, sparam, OBJPROP_TEXT);
         double v = ParseNum(t);

         if(n == "LAY_ED")
           {
            if(v >= 1)
               g_layers = (int)MathMax(1, MathMin(MAX_LAYERS, (int)v));
           }
         else if(n == "LOT_ED")
           {
            if(v > 0)
              {
               if(g_lotMode == LOT_FIXED)     g_lotFixed = v;
               else if(g_lotMode == LOT_RISK) g_riskPct  = v;
               else                           g_moneyPip = v;
              }
           }
         else if(n == "MULT_ED") ParseMult(t);
         else if(n == "E_EN") { if(PctValid(v, g_tpPct)) g_entryPct = v; else Alert("SD EA: Entry % harus > 0, < 50 dan di bawah TP %"); }
         else if(n == "E_TP") { if(PctValid(g_entryPct, v)) g_tpPct = v; else Alert("SD EA: TP % harus di antara Entry Buy dan Entry Sell"); }
         else if(n == "E_CL") { if(v >= 0) g_clPct = v; }
         else if(n == "E_SL") { if(v >= 0) g_slPct = v; }
         else if(n == "BE0")
           {
            if(v > 0) { g_floorManual = true; g_floorManualPx = NormPrice(v); }
            else        g_floorManual = false;
           }
         else if(n == "SE0")
           {
            if(v > 0) { g_ceilManual = true; g_ceilManualPx = NormPrice(v); }
            else        g_ceilManual = false;
           }
         else
            return;
         AfterChange(false);
        }
      else
         if(id == CHARTEVENT_OBJECT_DRAG)
           {
            if(!g_unlock)
               return;
            if(sparam == OBJ_PFX + "CEIL")
              {
               g_ceilManual   = true;
               g_ceilManualPx = NormPrice(ObjectGetDouble(0, sparam, OBJPROP_PRICE));
               AfterChange(false);
              }
            else
               if(sparam == OBJ_PFX + "FLR")
                 {
                  g_floorManual   = true;
                  g_floorManualPx = NormPrice(ObjectGetDouble(0, sparam, OBJPROP_PRICE));
                  AfterChange(false);
                 }
           }
  }

//+------------------------------------------------------------------+
//| Event EA                                                         |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpLayers < 1 || InpLayers > MAX_LAYERS)
     { Print("Jumlah layer harus 1 - ", MAX_LAYERS); return INIT_PARAMETERS_INCORRECT; }
   if(!PctValid(InpEntryZonePct, InpTPPct))
     { Print("Entry % harus > 0 dan < 50, TP % harus di antara Entry Buy dan Entry Sell"); return INIT_PARAMETERS_INCORRECT; }
   if(InpCLPct < 0 || InpSLPct < 0 || InpLayerCoverPct < 0 || InpLayerCoverPct > 100)
     { Print("Nilai CL / SL / sebaran layer tidak valid"); return INIT_PARAMETERS_INCORRECT; }
   if(InpBaseMin < 1 || InpBaseMax < InpBaseMin)
     { Print("Jumlah candle base tidak valid"); return INIT_PARAMETERS_INCORRECT; }

   //--- nilai awal dari input
   g_autoOn   = InpAutoTrade;
   g_lotMode  = InpLotMode;
   g_lotFixed = InpFixedLot;
   g_riskPct  = InpRiskPercent;
   g_moneyPip = InpMoneyPerPip;
   g_layers   = InpLayers;
   ParseMult(InpMultList);
   g_entryPct = InpEntryZonePct;
   g_tpPct    = InpTPPct;
   g_clPct    = InpCLPct;
   g_slPct    = InpSLPct;
   g_ceilManual = g_floorManual = false;
   g_ceilManualPx = g_floorManualPx = 0;
   g_placedSig = "";
   g_placedClSell = g_placedClBuy = 0;
   ResetPlaced();
   g_sellDone = g_buyDone = false;

   //--- pulihkan isian panel (kecuali saat parameter input diubah)
   if(InpRestorePanel && UninitializeReason() != REASON_PARAMETERS)
      LoadState();
   RebuildPlacedFromOrders();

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
   g_forceDetect = true;
   g_detOK       = false;
   g_lastBarTime = 0;
   g_drawSig     = "";
   g_status      = "Inisialisasi";

   g_sc = InpPanelScale * TerminalInfoInteger(TERMINAL_SCREEN_DPI) / 96.0;
   if(g_sc <= 0)
      g_sc = 1.0;

   LoadNews();
   UpdateNewsBlock();
   ComputeLevels();
   BuildPanel();
   EventSetTimer(1);
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   SaveState();
   if(g_atrHandle != INVALID_HANDLE)
      IndicatorRelease(g_atrHandle);
   ObjectsDeleteAll(0, OBJ_PFX);
   ObjectsDeleteAll(0, PNL_PFX);
   Comment("");
  }

void OnTimer()
  {
   if(TimeTradeServer() - g_newsLoaded >= 300)   // muat ulang kalender tiap 5 menit
      LoadNews();
   UpdateNewsBlock();
   if(!InpShowPanel)
      return;
   UpdateTimer();
   UpdateRunning();
   UpdateNews();
   ChartRedraw();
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
   CheckCutLoss(posS, posB);
   CountOrders(posS, posB, penS, penB);
   ProcessEvents(posS, posB);
   CheckTPShift(posS, posB);

   bool exposure = (posS + posB) > 0;
   if(!exposure)
      UpdateAutoZones();
   ComputeLevels();

   UpdateNewsBlock();
   string why = "";
   bool ok = FiltersOK(why);

   //--- jendela berita dimulai: hapus pending (sekali per jendela), dipasang lagi setelah berita
   if(g_autoOn && g_newsBlocked && InpNewsDeletePending && g_newsEnd != g_newsPurgedFor)
     {
      DeletePendings(0);
      ResetPlaced();
      g_newsPurgedFor = g_newsEnd;
      Print("Jendela berita: pending order dihapus, AUTO berhenti s/d ", FmtHM(g_newsEnd), " ", InpNewsTZLabel);
     }

   if(g_autoOn && !exposure && InpUseTimeFilter && InpDeleteOutsideHours && !InTradingHours())
     {
      if(penS + penB > 0)
         DeletePendings(0);
      ResetPlaced();
     }

   AutoEngine(posS, posB, ok);
   DrawChart(false);
   if(InpShowPanel)
     {
      UpdatePanel(ok ? "" : why);
      UpdateTimer();
      ChartRedraw();
     }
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
