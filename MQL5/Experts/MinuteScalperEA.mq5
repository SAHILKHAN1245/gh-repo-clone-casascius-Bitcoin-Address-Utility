//+------------------------------------------------------------------+
//|                                             MinuteScalperEA.mq5  |
//| Example MetaTrader 5 Expert Advisor for the 1-minute timeframe.  |
//| No trading system can guarantee that every trade will be profit. |
//+------------------------------------------------------------------+
#property copyright "Example implementation"
#property link      ""
#property version   "1.00"
#property strict
#property description "1-minute EMA/RSI/ATR scalping EA with risk controls, profit locking, breakeven and trailing stop."

#include <Trade/Trade.mqh>

input ENUM_TIMEFRAMES TradingTimeframe = PERIOD_M1;     // Intended chart timeframe
input double          RiskPercent      = 0.50;          // Account balance risked per trade
input double          FixedLot         = 0.00;          // > 0 overrides risk-based sizing
input int             FastEmaPeriod    = 9;             // Fast EMA period
input int             SlowEmaPeriod    = 21;            // Slow EMA period
input int             RsiPeriod        = 14;            // RSI period
input int             AtrPeriod        = 14;            // ATR period
input double          StopAtrMultiple  = 1.50;          // Stop-loss distance in ATRs
input double          TakeAtrMultiple  = 0.80;          // Take-profit distance in ATRs
input double          MinProfitMoney   = 0.20;          // Close open position once this profit is reached
input double          MaxSpreadPoints  = 25.0;          // Maximum spread allowed, in points
input int             MaxTradesPerDay  = 20;            // Daily trade cap
input int             CooldownSeconds  = 120;           // Minimum seconds between entries
input ulong           MagicNumber      = 2026051601;    // EA magic number
input bool            UseBreakeven     = true;          // Move SL to breakeven when trade is in profit
input double          BreakevenPoints  = 40.0;          // Profit in points before breakeven
input bool            UseTrailingStop  = true;          // Trail stop after breakeven
input double          TrailingPoints   = 60.0;          // Trailing stop distance in points

CTrade trade;

int      fastEmaHandle = INVALID_HANDLE;
int      slowEmaHandle = INVALID_HANDLE;
int      rsiHandle     = INVALID_HANDLE;
int      atrHandle     = INVALID_HANDLE;
datetime lastBarTime   = 0;
datetime lastTradeTime = 0;
int      tradesToday   = 0;
int      currentDay    = -1;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   if(TradingTimeframe != PERIOD_M1)
      Print("Warning: this EA is designed for PERIOD_M1. Current input timeframe is ", EnumToString(TradingTimeframe));

   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(10);

   fastEmaHandle = iMA(_Symbol, TradingTimeframe, FastEmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   slowEmaHandle = iMA(_Symbol, TradingTimeframe, SlowEmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   rsiHandle     = iRSI(_Symbol, TradingTimeframe, RsiPeriod, PRICE_CLOSE);
   atrHandle     = iATR(_Symbol, TradingTimeframe, AtrPeriod);

   if(fastEmaHandle == INVALID_HANDLE || slowEmaHandle == INVALID_HANDLE || rsiHandle == INVALID_HANDLE || atrHandle == INVALID_HANDLE)
   {
      Print("Failed to create one or more indicator handles. Error: ", GetLastError());
      return INIT_FAILED;
   }

   ResetDailyCounterIfNeeded();
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(fastEmaHandle != INVALID_HANDLE) IndicatorRelease(fastEmaHandle);
   if(slowEmaHandle != INVALID_HANDLE) IndicatorRelease(slowEmaHandle);
   if(rsiHandle     != INVALID_HANDLE) IndicatorRelease(rsiHandle);
   if(atrHandle     != INVALID_HANDLE) IndicatorRelease(atrHandle);
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   ResetDailyCounterIfNeeded();
   ManageOpenPosition();

   if(!IsNewBar())
      return;

   if(HasOpenPosition() || !CanOpenNewTrade())
      return;

   double fastEma[3], slowEma[3], rsi[2], atr[2];
   ArraySetAsSeries(fastEma, true);
   ArraySetAsSeries(slowEma, true);
   ArraySetAsSeries(rsi, true);
   ArraySetAsSeries(atr, true);

   if(CopyBuffer(fastEmaHandle, 0, 0, 3, fastEma) < 3 ||
      CopyBuffer(slowEmaHandle, 0, 0, 3, slowEma) < 3 ||
      CopyBuffer(rsiHandle,     0, 0, 2, rsi)     < 2 ||
      CopyBuffer(atrHandle,     0, 0, 2, atr)     < 2)
   {
      Print("Not enough indicator data yet. Error: ", GetLastError());
      return;
   }

   const bool bullishCross = fastEma[1] > slowEma[1] && fastEma[2] <= slowEma[2];
   const bool bearishCross = fastEma[1] < slowEma[1] && fastEma[2] >= slowEma[2];

   if(bullishCross && rsi[1] > 50.0 && rsi[1] < 70.0)
      OpenTrade(ORDER_TYPE_BUY, atr[1]);
   else if(bearishCross && rsi[1] < 50.0 && rsi[1] > 30.0)
      OpenTrade(ORDER_TYPE_SELL, atr[1]);
}

bool IsNewBar()
{
   const datetime barTime = iTime(_Symbol, TradingTimeframe, 0);
   if(barTime == 0 || barTime == lastBarTime)
      return false;

   lastBarTime = barTime;
   return true;
}

void ResetDailyCounterIfNeeded()
{
   MqlDateTime now;
   TimeToStruct(TimeCurrent(), now);
   if(now.day_of_year != currentDay)
   {
      currentDay = now.day_of_year;
      tradesToday = 0;
   }
}

bool CanOpenNewTrade()
{
   if(tradesToday >= MaxTradesPerDay)
      return false;

   if(TimeCurrent() - lastTradeTime < CooldownSeconds)
      return false;

   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const double spreadPoints = (ask - bid) / _Point;
   if(spreadPoints > MaxSpreadPoints)
   {
      Print("Spread too high: ", DoubleToString(spreadPoints, 1), " points");
      return false;
   }

   return true;
}

bool HasOpenPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      const ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;

      if(PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == (long)MagicNumber)
         return true;
   }
   return false;
}

void OpenTrade(const ENUM_ORDER_TYPE orderType, const double atrValue)
{
   if(atrValue <= 0.0)
      return;

   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const double price = (orderType == ORDER_TYPE_BUY) ? ask : bid;
   const double stopDistance = MathMax(atrValue * StopAtrMultiple, SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point);
   const double takeDistance = MathMax(atrValue * TakeAtrMultiple, SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point);
   const double volume = CalculateVolume(stopDistance);

   if(volume <= 0.0)
   {
      Print("Calculated volume is zero; trade skipped.");
      return;
   }

   double stopLoss = 0.0;
   double takeProfit = 0.0;
   if(orderType == ORDER_TYPE_BUY)
   {
      stopLoss = NormalizeDouble(price - stopDistance, _Digits);
      takeProfit = NormalizeDouble(price + takeDistance, _Digits);
   }
   else
   {
      stopLoss = NormalizeDouble(price + stopDistance, _Digits);
      takeProfit = NormalizeDouble(price - takeDistance, _Digits);
   }

   const bool sent = (orderType == ORDER_TYPE_BUY)
      ? trade.Buy(volume, _Symbol, 0.0, stopLoss, takeProfit, "M1 scalper buy")
      : trade.Sell(volume, _Symbol, 0.0, stopLoss, takeProfit, "M1 scalper sell");

   if(sent)
   {
      lastTradeTime = TimeCurrent();
      tradesToday++;
   }
   else
   {
      Print("Order failed. Retcode: ", trade.ResultRetcode(), " - ", trade.ResultRetcodeDescription());
   }
}

double CalculateVolume(const double stopDistance)
{
   const double minVolume = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   const double maxVolume = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   const double stepVolume = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(FixedLot > 0.0)
      return NormalizeVolume(FixedLot, minVolume, maxVolume, stepVolume);

   const double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   const double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(tickSize <= 0.0 || tickValue <= 0.0 || stopDistance <= 0.0)
      return 0.0;

   const double riskMoney = AccountInfoDouble(ACCOUNT_BALANCE) * RiskPercent / 100.0;
   const double lossPerLot = (stopDistance / tickSize) * tickValue;
   if(lossPerLot <= 0.0)
      return 0.0;

   return NormalizeVolume(riskMoney / lossPerLot, minVolume, maxVolume, stepVolume);
}

double NormalizeVolume(const double requested, const double minVolume, const double maxVolume, const double stepVolume)
{
   double volume = MathMax(minVolume, MathMin(maxVolume, requested));
   if(stepVolume > 0.0)
      volume = MathFloor(volume / stepVolume) * stepVolume;
   return NormalizeDouble(MathMax(minVolume, volume), 2);
}

void ManageOpenPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      const ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;

      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != (long)MagicNumber)
         continue;

      const double profit = PositionGetDouble(POSITION_PROFIT);
      if(profit >= MinProfitMoney)
      {
         trade.PositionClose(ticket);
         continue;
      }

      if(UseBreakeven || UseTrailingStop)
         UpdateProtectiveStop(ticket);
   }
}

void UpdateProtectiveStop(const ulong ticket)
{
   if(!PositionSelectByTicket(ticket))
      return;

   const ENUM_POSITION_TYPE type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   const double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   const double currentSl = PositionGetDouble(POSITION_SL);
   const double currentTp = PositionGetDouble(POSITION_TP);
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   double newSl = currentSl;
   if(type == POSITION_TYPE_BUY)
   {
      const double profitPoints = (bid - openPrice) / _Point;
      if(UseBreakeven && profitPoints >= BreakevenPoints && (currentSl == 0.0 || currentSl < openPrice))
         newSl = openPrice;
      if(UseTrailingStop && profitPoints >= BreakevenPoints)
         newSl = MathMax(newSl, bid - TrailingPoints * _Point);
      if(newSl > currentSl && newSl < bid)
         trade.PositionModify(ticket, NormalizeDouble(newSl, _Digits), currentTp);
   }
   else if(type == POSITION_TYPE_SELL)
   {
      const double profitPoints = (openPrice - ask) / _Point;
      if(UseBreakeven && profitPoints >= BreakevenPoints && (currentSl == 0.0 || currentSl > openPrice))
         newSl = openPrice;
      if(UseTrailingStop && profitPoints >= BreakevenPoints)
         newSl = (newSl == 0.0) ? ask + TrailingPoints * _Point : MathMin(newSl, ask + TrailingPoints * _Point);
      if((currentSl == 0.0 || newSl < currentSl) && newSl > ask)
         trade.PositionModify(ticket, NormalizeDouble(newSl, _Digits), currentTp);
   }
}
//+------------------------------------------------------------------+
