import Foundation

// MARK: - Trade-plan export
//
// Writing the plan down BEFORE the trade is the single cheapest discipline there
// is — it turns a vibe into entry / stop / target / size you can be held to. This
// renders an idea into a clean, copyable text plan (broker note, journal, message).
// Pure + tested. It restates the app's numbers and its caveat; it promises nothing.

enum StockSageTradePlan {
    /// Export-time quote check, independent of the research badge's overnight tolerance.
    /// nil means this check passed, NOT that risk/broker/execution checks passed.
    nonisolated static func draftOnlyStatus(symbol: String, priceAsOf: Date?,
                                            isSample: Bool = false, now: Date = Date()) -> String? {
        let reason: String
        if isSample {
            reason = "SAMPLE DATA — illustrative prices, not verified market quotes"
        } else if let priceAsOf {
            let age = now.timeIntervalSince(priceAsOf)
            if age.isFinite, age >= 0, age <= 60 { return nil }
            if !age.isFinite { reason = "quote time is invalid" }
            else if age < 0 { reason = "quote time is in the future" }
            else { reason = "quote is older than 60 seconds" }
        } else {
            reason = "quote time is unknown"
        }
        return "Draft only — refresh price\n\(symbol): PRICE NOT LIVE — \(reason)."
            + "\nNo order plan exported. Re-price from a current source quote and reconfirm before copying."
    }

    /// The allocation copy path uses the same rule; its on-screen research is unchanged.
    nonisolated static func allocationLine(_ position: AllocatedPosition, priceAsOf: Date?,
                                          isSample: Bool = false, now: Date = Date()) -> String {
        if let draft = draftOnlyStatus(symbol: position.symbol, priceAsOf: priceAsOf, isSample: isSample, now: now) {
            return draft
        }
        let p = position
        return "\(p.symbol): \(p.shares) sh · \(String(format: "%.2f%%", p.riskFraction * 100)) risk · \(StockSageCurrency.approxAmount(p.dollarsAtRisk, symbol: p.symbol)) at risk · \(StockSageCurrency.approxAmount(p.notional, symbol: p.symbol)) notional · Est. EV \(String(format: "%+.2fR (gross)", p.evR))"
    }


    // ALERT-FMT-1: thin alias onto the single shared formatter (StockSageCurrency.adaptivePrice,
    // pure, tested there) — keeps the pasted broker note consistent with what the sheet shows.
    // nonisolated so it can be called from the nonisolated text() function.
    nonisolated private static func adaptivePrice(_ v: Double) -> String { StockSageCurrency.adaptivePrice(v) }

    nonisolated static func text(symbol: String, market: String, price: Double,
                                 advice: TradeAdvice, rewardRisk: RewardRisk?,
                                 size: PositionSize?, flags: [RiskFlag],
                                 ladder: PartialLadder? = nil,
                                 chandelierLevel: Double? = nil,
                                 priceAsOf: Date? = nil, isSample: Bool = false,
                                 now: Date = Date()) -> String {
        if let draft = draftOnlyStatus(symbol: symbol, priceAsOf: priceAsOf, isSample: isSample, now: now) {
            return draft
        }
        var lines: [String] = []
        lines.append("TRADE PLAN — \(symbol) (\(market))")
        lines.append("Action: \(advice.action.rawValue) · signal strength \(Int(advice.conviction * 100))/100 · \(advice.regime.rawValue) — rules-based score, not a win probability")
        lines.append("Entry: \(adaptivePrice(price))")
        if let s = advice.stopPrice { lines.append("Stop: \(adaptivePrice(s))") }
        if let t = advice.targetPrice { lines.append("Target: \(adaptivePrice(t))") }
        if let rr = rewardRisk {
            lines.append(String(format: "R:R: %.1f gross (%@) — needs a >%.1f%% win-rate to break even",
                                rr.ratio, rr.quality.rawValue, rr.breakevenWinRate * 100))
        }
        // aa#4: scale-out ladder rungs — prices use adaptivePrice so sub-dollar names
        // never show "0.00" in the pasted plan, matching what the sheet displays.
        if let ld = ladder, !ld.rungs.isEmpty {
            let rungText = ld.rungs.map { "\(adaptivePrice($0.price)) (+\(String(format: "%.1f", $0.rMultiple))R)" }.joined(separator: " / ")
            lines.append(String(format: "Scale-out (⅓ each): %@ — blended exit +%.1fR. Assumes each level fills.", rungText, ld.blendedExitR))
        }
        // aa#4: chandelier exit level — adaptivePrice ensures sub-dollar levels show
        // real magnitude (e.g. "0.006200" not "0.00") matching the sheet's display.
        if let cl = chandelierLevel {
            lines.append("Chandelier exit: ~\(adaptivePrice(cl)) — a STARTING trailing level; move it up as new highs print, never down. An exit rule, not a target.")
        }
        if let ps = size {
            let atRisk = StockSageCurrency.approxAmount(ps.dollarsAtRisk, symbol: symbol)
            lines.append(String(format: "Size: %d shares · %@ at risk · %.0f%% of account",
                                ps.shares, atRisk, ps.pctOfAccount))
            if ps.pctOfAccount > 100 {
                lines.append(String(format: "⚠ Notional exceeds the account — needs margin/leverage; a gap THROUGH the stop can lose well more than the %@ stated risk.",
                                    atRisk))
            }
        }
        if !flags.isEmpty {
            lines.append("Risk flags: " + flags.map(\.label).joined(separator: ", "))
        }
        if !advice.rationale.isEmpty {
            lines.append("")
            lines.append("Why: " + advice.rationale.joined(separator: "; "))
        }
        lines.append("")
        lines.append(advice.caveat)
        return lines.joined(separator: "\n")
    }
}
