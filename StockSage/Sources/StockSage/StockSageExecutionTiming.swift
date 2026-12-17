import Foundation


enum StockSageExecutionTiming {
    nonisolated static let caveat =
        "A documented pattern (Lou-Polk-Skouras), not a promise for any single trade — timing an " +
        "entry doesn't change WHICH setups to take, only when to place an already-decided order."

    nonisolated static func sessionNote(action: TradeAdvice.Action, regime: TradeAdvice.Regime,
                                        symbol: String = "") -> String? {
        guard action == .strongBuy || action == .buy || action == .sell || action == .reduce else { return nil }
        switch regime {
        case .bullTrend, .bearTrend:
            let base = "Trend/momentum premia are documented to accrue almost entirely OVERNIGHT — " +
                       "entering near the close (to hold the position overnight) has historically captured " +
                       "more of this edge than a mid-session entry."
            // The measured microstructure numbers are US-only; show them only for US-listed symbols.
            let isUS = symbol.isEmpty || StockSageCurrency.currencyForSymbol(symbol) == "USD"
            guard isUS else {
                if symbol.uppercased().hasSuffix(".SR") {
                    return base + " Tadawul session: Sun–Thu, continuous 10:00–15:00 Riyadh with the " +
                           "closing auction to ~15:10 — \"near the close\" here means ~14:40–15:00 " +
                           "or the auction."
                }
                return base
            }
            return base + " Measured on this US universe (2026-07, 64 names): the close has the " +
                   "session's deepest liquidity (~20% of volume) at minute-ranges slightly above midday; " +
                   "the open is the costliest window (~3× midday ranges) — avoid it for these entries."
        case .range:
            return nil
        }
    }
}
