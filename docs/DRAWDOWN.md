# Why the longest run lasts three observations

Take the six synthetic values `[100, 90, 100, 90, 80, 70]`. Four are below 100. The return to 100 ends the first run after one observation. The second run lasts three.

From the repository root, run the [standalone check](../tools/check-drawdown.sh) with Swift 6 on your path. It compiles two files into a temporary executable. You can leave the app closed.

```sh
tools/check-drawdown.sh
```

Find the second of ten `PASS` lines.

```text
PASS [100.0, 90.0, 100.0, 90.0, 80.0, 70.0] → [0%, -10%, 0%, -10%, -20%, -30%]  worst −30.00%  longest run 3
```

## Trace the reset

[`underwater`](../StockSage/Sources/StockSage/StockSageDrawdown.swift#L32-L53) keeps a running peak. For each positive peak it calculates `(value / peak - 1) * 100`.

1. The first 90 gives `-10%`. The current run and the longest run are both one.
2. The next 100 equals the peak. The result is zero, so the current run resets. The longest run stays at one.
3. The final three values all sit below 100. At 70, the series ends at `-30%`, the worst depth is 30 and the longest run is three observations. The input has no timestamps, so the calculation cannot tell you how many days passed.

The [app's backtest](../StockSage/Sources/StockSage/StockSageStore.swift#L2370-L2397) passes `history.closes` to this function. The curve describes holding the underlying asset. The two strategy results live separately in `backtest` and `backtestTrail`. The standalone check uses [fixed arrays](../tools/CheckDrawdown.swift#L5-L16) and skips the history request.

## If a result looks wrong

- **Four instead of three.** Check the zero case in the loop. Resetting only on a new high joins the two runs. The [recovery test](../StockSageTests/StockSageDrawdownTests.swift#L34-L39) catches that mistake.
- **A depth of 0.30 instead of 30.** [`maxDrawdown`](../StockSage/Sources/StockSage/StockSageDrawdown.swift#L11-L26) stores a positive percentage. The separate [`DrawdownScenario.drawdownPct`](../StockSage/Sources/StockSage/StockSageDrawdownScenario.swift#L12-L21) stores a fraction. Check the type before converting units.
- **A tiny loss reads as zero.** Check the unrounded series before changing the label. For `[100, 99.999]`, the [formatting test](../StockSageTests/StockSageDrawdownTests.swift#L18-L22) expects `under 0.01%`. Use `isEmpty` to distinguish an empty input from a flat path. Both have zero depth.

The [runner](../tools/CheckDrawdown.swift#L18-L30) stops at the first mismatch and prints the input, expected values and actual result. Rerun the check after a change. For the full app and native tests, see [Run on macOS](../README.md#run-on-macos).
