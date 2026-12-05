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
#property description "EMA 6070 Crossover"

#include <Trade/Trade.mqh>

CTrade trade;

//--- Strategy settings
input int FastEMA = 60;
input int SlowEMA = 70;
input ENUM_TIMEFRAMES SignalTF = PERIOD_M1;

//--- Sideways market switch (Choppiness Index)
input bool UseChopFilter = true;    // EA is switched OFF while the market is sideways
input int ChopPeriod = 14;          // Choppiness Index period
input double ChopLevel = 61.8;      // CHOP above this level = sideways market (EA OFF)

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
bool chopPaused = false;   // true while the EA is switched off by the Choppiness filter

//+------------------------------------------------------------------+
int OnInit()
  {
   if(FastEMA <= 0 || SlowEMA <= 0 ||
      FastEMA >= SlowEMA || Lots <= 0 ||
      StopLossPrice <= 0 || TakeProfitPrice <= 0 ||
      (UseChopFilter && (ChopPeriod < 2 ||
                         ChopLevel <= 0 || ChopLevel >= 100)))
     {
      Print("Invalid EA parameters.");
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

// Choppiness Index on the last closed candle.
   double chop = 0;

   if(UseChopFilter && !CalcChoppiness(chop))
      return;

// Mark this candle as processed after data is available.
   lastBarTime = barTime;

// Sideways market switch: while CHOP is above the level the EA is OFF
// (no new signals handled). Open positions keep their SL/TP.
   if(UseChopFilter)
     {
      bool sideways = (chop > ChopLevel);

      if(sideways != chopPaused)
        {
         chopPaused = sideways;
         Print("Choppiness ", DoubleToString(chop, 1),
               (sideways ? " > " : " <= "),
               DoubleToString(ChopLevel, 1),
               (sideways ? ": sideways market, EA switched OFF"
                : ": trending market, EA switched ON"));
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
//| Choppiness Index over the last ChopPeriod closed candles:        |
//|   CHOP = 100 * log10( sum(TR) / (highest high - lowest low) )    |
//|                / log10(ChopPeriod)                               |
//| High values (> ~61.8) = sideways, low values (< ~38.2) = trend.  |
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
