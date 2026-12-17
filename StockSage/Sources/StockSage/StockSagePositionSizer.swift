import Foundation

// MARK: - Position-size calculator
//
// The one habit that separates survivors: size by the LOSS, not the hope. Decide
// how much of the account you'll lose if the stop is hit (e.g. 1%), and the share
// count falls out of the stop distance. This makes risk the input and size the
// output — never the reverse. Pure + tested. It sizes the loss; it promises nothing
// about the gain.

struct PositionSize: Sendable, Equatable {
    let shares: Int            // whole shares (rounded DOWN — never over-risk)
    let dollarsAtRisk: Double  // RAW quote units lost at the stop (not necessarily USD)
    let notional: Double       // shares × entry, in RAW quote units
    let pctOfAccount: Double    // notional ÷ account, %
    let riskPerShare: Double
}

enum StockSagePositionSizer {
    nonisolated static let unavailableFXMessage = "FX rate unavailable or invalid — missing, stale, or unverified. Cannot size this trade from a USD account; refresh FX before preparing an order."

    /// Size so a stop-out loses ≈ `riskFraction` of `account`. nil for invalid
    /// inputs (non-positive) or entry == stop (undefined risk → not infinite size).
    /// All money inputs must already use the SAME currency and quote unit.
    nonisolated static func size(account: Double, riskFraction: Double,
                                 entry: Double, stop: Double) -> PositionSize? {
        // .isFinite matters: a field of "inf"/"infinity" parses to +Infinity, which passes `> 0`
        // and would trap at Int(.infinity) below (a hard crash that persists via UserDefaults).
        guard account > 0, riskFraction > 0, entry > 0, stop > 0,
              account.isFinite, riskFraction.isFinite, entry.isFinite, stop.isFinite else { return nil }
        let riskPerShare = abs(entry - stop)
        guard riskPerShare > 0 else { return nil }
        let riskBudget = account * riskFraction
        // Int(exactly:) is the correct overflow guard: `raw <= Double(Int.max)` PASSES at raw == 2^63
        // (Double(Int.max) rounds UP to 2^63), then Int(2^63) still traps. Int(exactly:) returns nil there.
        let raw = (riskBudget / riskPerShare).rounded(.down)
        guard raw.isFinite, raw >= 0, let shares = Int(exactly: raw) else { return nil }
        let notional = Double(shares) * entry
        let atRisk = Double(shares) * riskPerShare
        let pct = notional / account * 100
        guard notional.isFinite, atRisk.isFinite, pct.isFinite else { return nil }
        return PositionSize(
            shares: shares,
            dollarsAtRisk: atRisk,
            notional: notional,
            pctOfAccount: pct,
            riskPerShare: riskPerShare)
    }

    nonisolated static func size(accountUSD: Double, riskFraction: Double,
                                 entry: Double, stop: Double,
                                 rawUnitToUSD: Double) -> PositionSize? {
        guard rawUnitToUSD > 0, rawUnitToUSD.isFinite else { return nil }
        return size(account: accountUSD / rawUnitToUSD, riskFraction: riskFraction,
                    entry: entry, stop: stop)
    }

    nonisolated static func size(account: Double, riskFraction: Double,
                                 entry: Double, stop: Double,
                                 symbol: String, fxRatesToUSD: [String: Double]) -> PositionSize? {
        guard let rawUnit = rawQuoteUnitToUSD(symbol: symbol, fxRatesToUSD: fxRatesToUSD) else { return nil }
        return size(accountUSD: account, riskFraction: riskFraction, entry: entry, stop: stop,
                    rawUnitToUSD: rawUnit)
    }

    nonisolated static func rawQuoteUnitToUSD(symbol: String, fxRatesToUSD: [String: Double]) -> Double? {
        let ccy = StockSageCurrency.conversionCurrencyForSymbol(symbol)
        if ccy == "USD" { return 1 }
        guard let rate = fxRatesToUSD[ccy], rate > 0, rate.isFinite else { return nil }
        let rawUnit = StockSageCurrency.majorUnitValue(symbol: symbol, rawValue: 1) * rate
        return rawUnit > 0 && rawUnit.isFinite ? rawUnit : nil
    }

    nonisolated static func summaryLine(_ ps: PositionSize, riskPct: Double, symbol: String = "",
                                        pctOverride: Double? = nil) -> String {
        let atRisk = symbol.isEmpty ? String(format: "≈$%.0f", ps.dollarsAtRisk)
                                    : StockSageCurrency.approxAmount(ps.dollarsAtRisk, symbol: symbol)
        let base = String(format: "%d shares %@ at risk (%.0f%% of acct) at %.1f%%/trade — sizes the LOSS, not a profit promise.",
               ps.shares, atRisk, pctOverride ?? ps.pctOfAccount, riskPct)
        guard ps.shares == 0 else { return base }
        return base + " Below the 1-share minimum at your account size — not fundable as sized."
    }
}
