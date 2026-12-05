//+------------------------------------------------------------------+
//|                                                      Tijelll.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property version   "1.00"
//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+

#property strict
#property version "1.00"
#property description "EMA 6070 Crossover + Sideways Market Tracker switch"

#include <Trade/Trade.mqh>

CTrade trade;

//--- Sideways switch type
enum ENUM_SIDEWAYS_FILTER
  {
   SIDEWAYS_OFF  = 0,   // Off (EA always active)
   SIDEWAYS_SMT  = 1,   // Sideways Market Tracker (EMA compression)
   SIDEWAYS_CHOP = 2    // Choppiness Index
  };

//--- Strategy settings
input int FastEMA = 60;
input int SlowEMA = 70;
input ENUM_TIMEFRAMES SignalTF = PERIOD_M1;

//--- Sideways market switch: EA is OFF while a sideways market is detected
input ENUM_SIDEWAYS_FILTER SidewaysFilter = SIDEWAYS_SMT;

//--- Sideways Market Tracker (SMT) settings
input int SmtFastEMA = 9;                // SMT Fast EMA
input int SmtSlowEMA = 21;               // SMT Slow EMA
input int SmtMinBars = 4;                // Min sideways bars before the EA is switched OFF
input int SmtSlopeLookback = 4;          // Flatness lookback bars
input bool SmtUseAtr = true;             // Adaptive (ATR) thresholds
input int SmtAtrLen = 14;                // ATR length
input double SmtGapAtrMult = 0.5;        // Max EMA gap (x ATR)
input double SmtSlopeAtrMult = 0.6;      // Max EMA21 move over lookback (x ATR)
input double SmtMaxGapPct = 1.8;         // Fixed mode: max EMA gap (%)
input double SmtMaxSlopePct = 2.0;       // Fixed mode: max EMA21 slope (%)
input bool SmtUseBreak = true;           // End sideways on strong price move
input double SmtCloseDistAtr = 1.0;      // Max close distance from EMA21 (x ATR)
input double SmtBigBarAtr = 2.0;         // Max single-bar range (x ATR)
input bool SmtUseEr = false;             // Require low Efficiency Ratio
input int SmtErLen = 10;                 // ER length
input double SmtErMax = 0.35;            // Max Efficiency Ratio
input int SmtHistoryBars = 500;          // Bars used to warm up the SMT calculation

//--- Choppiness Index settings (used only when SidewaysFilter = SIDEWAYS_CHOP)
input int ChopPeriod = 14;               // Choppiness Index period
input double ChopLevel = 61.8;           // CHOP above this level = sideways market (EA OFF)

//--- Risk settings
input double Lots = 0.1;
input double StopLossPrice = 1000.0;
input double TakeProfitPrice = 1000.0;
input ulong MagicNumber = 921022;
input int MaxDeviationPoints = 30;

//--- Indicator handles
int fastHandle = INVALID_HANDLE;
int slowHandle = INVALID_HANDLE;

datetime lastBarTime = 0;
bool sidewaysPaused = false;   // true while the EA is switched off by the sideways filter

//+------------------------------------------------------------------+
int OnInit()
  {
   if(FastEMA <= 0 || SlowEMA <= 0 ||
      FastEMA >= SlowEMA || Lots <= 0 ||
      StopLossPrice <= 0 || TakeProfitPrice <= 0)
     {
      Print("Invalid EA parameters.");
      return INIT_PARAMETERS_INCORRECT;
     }

   if(SidewaysFilter == SIDEWAYS_SMT &&
      (SmtFastEMA < 1 || SmtSlowEMA < 1 || SmtMinBars < 1 ||
       SmtSlopeLookback < 1 || SmtAtrLen < 1 || SmtErLen < 2 ||
       SmtGapAtrMult <= 0 || SmtSlopeAtrMult <= 0 ||
       SmtHistoryBars < 100))
     {
      Print("Invalid Sideways Market Tracker parameters.");
      return INIT_PARAMETERS_INCORRECT;
     }

   if(SidewaysFilter == SIDEWAYS_CHOP &&
      (ChopPeriod < 2 || ChopLevel <= 0 || ChopLevel >= 100))
     {
      Print("Invalid Choppiness parameters.");
      return INIT_PARAMETERS_INCORRECT;
     }

   fastHandle = iMA(_Symbol, SignalTF, FastEMA,
                    0, MODE_EMA, PRICE_CLOSE);

   slowHandle = iMA(_Symbol, SignalTF, SlowEMA,
                    0, MODE_EMA, PRICE_CLOSE);

   if(fastHandle == INVALID_HANDLE ||
      slowHandle == INVALID_HANDLE)
     {
      Print("Failed to initialize EMA indicators.");
      return INIT_FAILED;
     }

   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(MaxDeviationPoints);
   trade.SetTypeFillingBySymbol(_Symbol);

   Print("Gold EMA Crossover initialized on ", _Symbol);
   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   if(fastHandle != INVALID_HANDLE)
      IndicatorRelease(fastHandle);

   if(slowHandle != INVALID_HANDLE)
      IndicatorRelease(slowHandle);
  }

//+------------------------------------------------------------------+
void OnTick()
  {
// Process signals once per new candle.
   datetime barTime = iTime(_Symbol, SignalTF, 0);

   if(barTime == 0 || barTime == lastBarTime)
      return;

   if(BarsCalculated(fastHandle) < SlowEMA + 3 ||
      BarsCalculated(slowHandle) < SlowEMA + 3)
      return;

   double fast[2];
   double slow[2];

// Copy closed candles: shift 1 and shift 2.
// Array index 0 = older candle, index 1 = newer.
   if(CopyBuffer(fastHandle, 0, 1, 2, fast) != 2 ||
      CopyBuffer(slowHandle, 0, 1, 2, slow) != 2)
      return;

// Sideways detection on the last closed candle.
   bool sideways = false;
   string sidewaysInfo = "";

   if(SidewaysFilter == SIDEWAYS_SMT)
     {
      int run = 0;

      if(!CalcSMT(run))
         return;

      sideways = (run >= SmtMinBars);
      sidewaysInfo = "SMT run=" + IntegerToString(run) +
                     " bars (min " + IntegerToString(SmtMinBars) + ")";
     }
   else
      if(SidewaysFilter == SIDEWAYS_CHOP)
        {
         double chop = 0;

         if(!CalcChoppiness(chop))
            return;

         sideways = (chop > ChopLevel);
         sidewaysInfo = "CHOP=" + DoubleToString(chop, 1) +
                        " (level " + DoubleToString(ChopLevel, 1) + ")";
        }

// Mark this candle as processed after data is available.
   lastBarTime = barTime;

// Sideways market switch: while sideways is detected the EA is OFF
// (no new signals handled). Open positions keep their SL/TP.
   if(SidewaysFilter != SIDEWAYS_OFF)
     {
      if(sideways != sidewaysPaused)
        {
         sidewaysPaused = sideways;
         Print(sidewaysInfo,
               (sideways ? ": sideways market, EA switched OFF"
                : ": no sideways market, EA switched ON"));
        }

      if(sideways)
         return;
     }

   bool buySignal =
      (fast[0] <= slow[0] && fast[1] > slow[1]);

   bool sellSignal =
      (fast[0] >= slow[0] && fast[1] < slow[1]);

   if(!buySignal && !sellSignal)
      return;

// Check positions belonging to this EA and symbol.
   bool hasPosition = false;
   ENUM_POSITION_TYPE positionType = POSITION_TYPE_BUY;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);

      if(ticket == 0)
         continue;

      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;

      if((ulong)PositionGetInteger(POSITION_MAGIC)
         != MagicNumber)
         continue;

      hasPosition = true;
      positionType =
         (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      break;
     }

// Do not open a duplicate position in the same direction.
   if(hasPosition)
     {
      if((buySignal && positionType == POSITION_TYPE_BUY) ||
         (sellSignal && positionType == POSITION_TYPE_SELL))
         return;

      // Close the EA's existing position on an opposite signal.
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong ticket = PositionGetTicket(i);

         if(ticket == 0)
            continue;

         if(PositionGetString(POSITION_SYMBOL) != _Symbol)
            continue;

         if((ulong)PositionGetInteger(POSITION_MAGIC)
            != MagicNumber)
            continue;

         if(!trade.PositionClose(ticket) ||
            !TradeResultOK())
           {
            Print("Close failed: ", trade.ResultRetcodeDescription());
            return;
           }
        }
     }

   MqlTick tick;

   if(!SymbolInfoTick(_Symbol, tick))
      return;

   double volume = NormalizeVolume(Lots);

   if(volume <= 0)
     {
      Print("Invalid volume for this broker.");
      return;
     }

   double sl = 0;
   double tp = 0;
   double price = 0;

   if(buySignal)
     {
      price = tick.ask;
      sl = NormalizeDouble(
              price - StopLossPrice, _Digits);
      tp = NormalizeDouble(
              price + TakeProfitPrice, _Digits);

      if(!StopsAreValid(price, sl, tp, true))
        {
         Print("BUY stops too close to market price.");
         return;
        }

      if(!trade.Buy(volume, _Symbol, 0, sl, tp,
                    "EMA crossover BUY"))
        {
         Print("BUY request failed: ",
               trade.ResultRetcodeDescription());
         return;
        }

      if(!TradeResultOK())
         Print("BUY not confirmed: ",
               trade.ResultRetcodeDescription());
     }
   else
      if(sellSignal)
        {
         price = tick.bid;
         sl = NormalizeDouble(
                 price + StopLossPrice, _Digits);
         tp = NormalizeDouble(
                 price - TakeProfitPrice, _Digits);

         if(!StopsAreValid(price, sl, tp, false))
           {
            Print("SELL stops too close to market price.");
            return;
           }

         if(!trade.Sell(volume, _Symbol, 0, sl, tp,
                        "EMA crossover SELL"))
           {
            Print("SELL request failed: ",
                  trade.ResultRetcodeDescription());
            return;
           }

         if(!TradeResultOK())
            Print("SELL not confirmed: ",
                  trade.ResultRetcodeDescription());
        }
  }

//+------------------------------------------------------------------+
//| Wilder / RMA smoothing (same as TradingView ta.rma / ta.atr).    |
//+------------------------------------------------------------------+
double Rma(double prev, double x, int n, int len)
  {
   return (n <= len) ? (prev * (n - 1) + x) / n
          : (prev * (len - 1) + x) / len;
  }

//+------------------------------------------------------------------+
//| Sideways Market Tracker (port of the TradingView indicator).     |
//| A bar is "raw sideways" when ALL of these hold:                  |
//|   - EMA fast/slow gap is small   (<= GapAtrMult  x ATR)          |
//|   - EMA slow is flat over lookback (<= SlopeAtrMult x ATR)       |
//|   - no strong move: |close-EMA slow| <= CloseDistAtr x ATR and   |
//|     bar range <= BigBarAtr x ATR            (if SmtUseBreak)     |
//|   - Efficiency Ratio <= SmtErMax            (if SmtUseEr)        |
//| run = number of consecutive raw-sideways bars ending at the last |
//| closed candle. Sideways is confirmed when run >= SmtMinBars.     |
//+------------------------------------------------------------------+
bool CalcSMT(int &run)
  {
   MqlRates r[];   // r[0] = oldest, r[n-1] = last closed candle

   int n = CopyRates(_Symbol, SignalTF, 1, SmtHistoryBars, r);
   int need = MathMax(MathMax(SmtSlopeLookback, SmtErLen),
                      MathMax(SmtSlowEMA, SmtAtrLen)) + SmtMinBars + 10;

   if(n < need)
      return false;

   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0)
      tickSize = _Point;

   double ema21Hist[];
   ArrayResize(ema21Hist, n);

   double emaF = r[0].close;
   double emaS = r[0].close;
   double atr  = r[0].high - r[0].low;

   ema21Hist[0] = emaS;
   run = 0;

   for(int i = 1; i < n; i++)
     {
      double c = r[i].close;

      emaF += (c - emaF) * 2.0 / (SmtFastEMA + 1);
      emaS += (c - emaS) * 2.0 / (SmtSlowEMA + 1);
      ema21Hist[i] = emaS;

      double tr = MathMax(r[i].high - r[i].low,
                  MathMax(MathAbs(r[i].high - r[i - 1].close),
                          MathAbs(r[i].low - r[i - 1].close)));
      atr = Rma(atr, tr, i + 1, SmtAtrLen);

      //--- EMA gap
      double gap = MathAbs(emaF - emaS);
      bool gapOk;

      if(SmtUseAtr)
         gapOk = (gap <= SmtGapAtrMult * atr);
      else
         gapOk = (gap / MathMax(MathAbs(emaS), tickSize) * 100.0
                  <= SmtMaxGapPct);

      //--- EMA slow flatness
      bool slopeOk = false;

      if(i >= SmtSlopeLookback)
        {
         double prev = ema21Hist[i - SmtSlopeLookback];
         double move = MathAbs(emaS - prev);

         if(SmtUseAtr)
            slopeOk = (move <= SmtSlopeAtrMult * atr);
         else
            slopeOk = (move / MathMax(MathAbs(prev), tickSize) * 100.0
                       <= SmtMaxSlopePct);
        }

      //--- strong move filter
      bool priceOk = true;

      if(SmtUseBreak)
         priceOk = (MathAbs(c - emaS) <= SmtCloseDistAtr * atr &&
                    (r[i].high - r[i].low) <= SmtBigBarAtr * atr);

      //--- efficiency ratio (optional)
      bool erOk = true;

      if(SmtUseEr)
        {
         erOk = false;

         if(i >= SmtErLen)
           {
            double chgSum = 0;

            for(int k = 0; k < SmtErLen; k++)
               chgSum += MathAbs(r[i - k].close - r[i - k - 1].close);

            double er = (chgSum == 0)
                        ? 0.0
                        : MathAbs(c - r[i - SmtErLen].close) / chgSum;

            erOk = (er <= SmtErMax);
           }
        }

      bool rawSideways = (gapOk && slopeOk && priceOk && erOk);
      run = rawSideways ? run + 1 : 0;
     }

   return true;
  }

//+------------------------------------------------------------------+
//| Choppiness Index over the last ChopPeriod closed candles:        |
//|   CHOP = 100 * log10( sum(TR) / (highest high - lowest low) )    |
//|                / log10(ChopPeriod)                               |
//+------------------------------------------------------------------+
bool CalcChoppiness(double &chop)
  {
   MqlRates r[];   // r[0] = oldest, only used for its close (true range)

   if(CopyRates(_Symbol, SignalTF, 1, ChopPeriod + 1, r)
      != ChopPeriod + 1)
      return false;

   double sumTR = 0;
   double hh = r[1].high;
   double ll = r[1].low;

   for(int i = 1; i <= ChopPeriod; i++)
     {
      double tr = MathMax(r[i].high, r[i - 1].close)
                  - MathMin(r[i].low, r[i - 1].close);

      sumTR += tr;
      hh = MathMax(hh, r[i].high);
      ll = MathMin(ll, r[i].low);
     }

   double range = hh - ll;

   if(range <= 0 || sumTR <= 0)
     {
      chop = 100.0;   // no movement at all: treat as sideways
      return true;
     }

   chop = 100.0 * MathLog10(sumTR / range)
          / MathLog10((double)ChopPeriod);

   return true;
  }

//+------------------------------------------------------------------+
bool TradeResultOK()
  {
   uint rc = trade.ResultRetcode();

   return (rc == TRADE_RETCODE_DONE ||
           rc == TRADE_RETCODE_DONE_PARTIAL ||
           rc == TRADE_RETCODE_PLACED);
  }

//+------------------------------------------------------------------+
double NormalizeVolume(double requested)
  {
   double minVol = SymbolInfoDouble(
                      _Symbol, SYMBOL_VOLUME_MIN);
   double maxVol = SymbolInfoDouble(
                      _Symbol, SYMBOL_VOLUME_MAX);
   double step = SymbolInfoDouble(
                    _Symbol, SYMBOL_VOLUME_STEP);

   if(step <= 0 || requested < minVol ||
      requested > maxVol)
      return 0;

   double volume =
      MathFloor(requested / step + 1e-8) * step;

   if(volume < minVol)
      return 0;

   return NormalizeDouble(volume, 8);
  }

//+------------------------------------------------------------------+
bool StopsAreValid(double price, double sl,
                   double tp, bool isBuy)
  {
   long stopsLevel = SymbolInfoInteger(
                        _Symbol, SYMBOL_TRADE_STOPS_LEVEL);

   double minDistance = stopsLevel * _Point;

   if(isBuy)
     {
      if(sl >= price || tp <= price)
         return false;

      if(price - sl < minDistance ||
         tp - price < minDistance)
         return false;
     }
   else
     {
      if(sl <= price || tp >= price)
         return false;

      if(sl - price < minDistance ||
         price - tp < minDistance)
         return false;
     }

   return true;
  }
//+------------------------------------------------------------------+
