import Foundation


enum StockSageCompoundingHorizon {
    nonisolated static let caveat =
        "A HYPOTHETICAL scenario, not a forecast — actual is typically slower and riskier " +
        "(slippage, partial fills, reversal losses, regime shifts). Compounding an uncertain " +
        "weekly estimate over months multiplies its uncertainty; treat this as a rough " +
        "order-of-magnitude, not a plan."

    /// Weeks to compound at `weeklyReturn` (a FRACTIONAL weekly return — e.g. 0.01 = 1%/week,
    /// NOT a raw R-multiple) up to `target`× starting capital: solves
    /// `target = (1 + weeklyReturn)^weeks` for `weeks`, compounding once per week (the
    /// natural cadence of a weekly estimate). nil when there's nothing to project
    /// (weeklyReturn <= 0, or non-finite input); 0 when already at/past the target
    /// (target <= 1).
    nonisolated static func weeksToTarget(weeklyReturn: Double, target: Double = 2.0) -> Double? {
        guard weeklyReturn.isFinite, target.isFinite else { return nil }
        guard target > 1 else { return 0 }
        guard weeklyReturn > 0 else { return nil }
        let base = 1 + weeklyReturn
        guard base > 0 else { return nil }
        let weeks = log(target) / log(base)
        guard weeks.isFinite, weeks >= 0 else { return nil }
        return weeks
    }
}
