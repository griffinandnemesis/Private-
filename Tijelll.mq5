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
input int ExitEMA = 13;   // EMA used for the exit rule (replaces fixed SL/TP)
input ENUM_TIMEFRAMES SignalTF = PERIOD_M1;

//--- Risk settings
input double Lots = 0.1;
input ulong MagicNumber = 921022;
input int MaxDeviationPoints = 30;

//--- Indicator handles
int fastHandle = INVALID_HANDLE;
int slowHandle = INVALID_HANDLE;
int exitHandle = INVALID_HANDLE;

datetime lastBarTime = 0;

//+------------------------------------------------------------------+
int OnInit()
  {
   if(FastEMA <= 0 || SlowEMA <= 0 ||
      FastEMA >= SlowEMA || Lots <= 0 ||
      ExitEMA <= 0)
     {
      Print("Invalid EA parameters.");
      return INIT_PARAMETERS_INCORRECT;
     }

   fastHandle = iMA(_Symbol, SignalTF, FastEMA,
                    0, MODE_EMA, PRICE_CLOSE);

   slowHandle = iMA(_Symbol, SignalTF, SlowEMA,
                    0, MODE_EMA, PRICE_CLOSE);

   exitHandle = iMA(_Symbol, SignalTF, ExitEMA,
                    0, MODE_EMA, PRICE_CLOSE);

   if(fastHandle == INVALID_HANDLE ||
      slowHandle == INVALID_HANDLE ||
      exitHandle == INVALID_HANDLE)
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

   if(exitHandle != INVALID_HANDLE)
      IndicatorRelease(exitHandle);
  }

//+------------------------------------------------------------------+
void OnTick()
  {
// Process signals once per new candle.
   datetime barTime = iTime(_Symbol, SignalTF, 0);

   if(barTime == 0 || barTime == lastBarTime)
      return;

   if(BarsCalculated(fastHandle) < SlowEMA + 3 ||
      BarsCalculated(slowHandle) < SlowEMA + 3 ||
      BarsCalculated(exitHandle) < ExitEMA + 3)
      return;

   double fast[2];
   double slow[2];

// Copy closed candles: shift 1 and shift 2.
// Array index 0 = older candle, index 1 = newer.
   if(CopyBuffer(fastHandle, 0, 1, 2, fast) != 2 ||
      CopyBuffer(slowHandle, 0, 1, 2, slow) != 2)
      return;

// Mark this candle as processed after data is available.
   lastBarTime = barTime;

// Exit rule: close BUY when the whole closed candle (body + wick) is below
// EMA 13, close SELL when the whole closed candle is above EMA 13.
   CloseOnExitEMA();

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

   double volume = NormalizeVolume(Lots);

   if(volume <= 0)
     {
      Print("Invalid volume for this broker.");
      return;
     }

// No fixed SL/TP: positions are closed by the EMA 13 exit rule above.
   if(buySignal)
     {
      if(!trade.Buy(volume, _Symbol, 0, 0, 0,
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
         if(!trade.Sell(volume, _Symbol, 0, 0, 0,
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
//| Close EA positions when the last closed candle (high AND low,    |
//| i.e. body + wick) is entirely beyond EMA 13 against the trade.   |
//|   BUY  : candle high < EMA 13  (whole candle below)              |
//|   SELL : candle low  > EMA 13  (whole candle above)              |
//+------------------------------------------------------------------+
void CloseOnExitEMA()
  {
   double ema[1];

   if(CopyBuffer(exitHandle, 0, 1, 1, ema) != 1)
      return;

   double candleHigh = iHigh(_Symbol, SignalTF, 1);
   double candleLow  = iLow(_Symbol, SignalTF, 1);

   if(candleHigh <= 0 || candleLow <= 0)
      return;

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

      ENUM_POSITION_TYPE type =
         (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);

      bool closeBuy  = (type == POSITION_TYPE_BUY  && candleHigh < ema[0]);
      bool closeSell = (type == POSITION_TYPE_SELL && candleLow  > ema[0]);

      if(!closeBuy && !closeSell)
         continue;

      if(!trade.PositionClose(ticket) || !TradeResultOK())
         Print("EMA ", ExitEMA, " exit close failed: ",
               trade.ResultRetcodeDescription());
     }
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
