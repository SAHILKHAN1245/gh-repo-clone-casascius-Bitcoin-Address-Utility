# MetaTrader 5 1-Minute Scalper EA

This repository includes `MQL5/Experts/MinuteScalperEA.mq5`, an example MetaTrader 5 Expert Advisor for the 1-minute timeframe.

## Important limitation

No bot can guarantee that every trade will be profitable. The EA is designed to **seek small profits** with strict risk controls, but live results depend on spread, slippage, broker execution, market volatility, symbol behavior, and parameter tuning.

Always forward-test on a demo account before considering live use.

## Strategy overview

- Runs on `PERIOD_M1` by default.
- Enters on a 9/21 EMA crossover.
- Filters entries with RSI so the EA avoids obvious overbought or oversold conditions.
- Uses ATR-based stop-loss and take-profit distances.
- Uses optional breakeven and trailing-stop management.
- Closes an open EA position when floating profit reaches `MinProfitMoney`.
- Limits trading by spread, cooldown, and maximum trades per day.

## Installation

1. Open MetaTrader 5.
2. Select **File → Open Data Folder**.
3. Copy `MQL5/Experts/MinuteScalperEA.mq5` into the terminal's `MQL5/Experts` folder.
4. In MetaEditor, compile the file.
5. Attach the EA to a 1-minute chart and enable Algo Trading.

## Suggested starting settings

Start conservatively on a demo account:

- `RiskPercent`: `0.25` to `0.50`
- `FixedLot`: `0.00` for risk-based sizing, or a tiny fixed lot for testing
- `MaxSpreadPoints`: adjust to the symbol and broker
- `MinProfitMoney`: set higher than the combined effect of commission and typical slippage
- `MaxTradesPerDay`: keep low until the strategy is proven in forward testing

## Testing checklist

1. Backtest on several months of 1-minute data with realistic spread and commission.
2. Run at least two weeks on a demo account.
3. Compare results across different symbols and trading sessions.
4. Stop using or retune the EA if drawdown exceeds your risk tolerance.
