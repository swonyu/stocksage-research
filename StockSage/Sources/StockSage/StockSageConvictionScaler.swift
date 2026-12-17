import Foundation


enum StockSageConvictionScaler {
    nonisolated static let caveat =
        "Conviction scales SIZE, not odds — conviction is rule strength, not win probability; " +
        "bigger positions amplify both wins and losses. Never skip the stop."

    /// Hard ceiling: whatever conviction/regime say, never risk more than this share of the
    /// account on a single trade.
    nonisolated static let maxRiskFraction = 0.02
    /// Floor: even rock-bottom conviction in a crisis regime still risks at least this much — the
    /// scaler shrinks size, it does not fully zero out a genuine buy signal.
    nonisolated static let minRiskFraction = 0.005

    /// `base` (the flat per-trade risk budget — pass `StockSageAdvisor.riskPerTrade`, 1%, to match
    /// today's default) scaled by conviction (0.5× at conviction 0 → 1.5× at conviction ≥ 1.0) and
    /// by `regimeBias` (`MarketRegime.sizingBias` — 0.25 crisis … 1.25 strong bull), then re-capped
    /// at `maxRiskFraction` (2%) and floored at `min(minRiskFraction, base × 0.5)`. Non-finite/
    /// non-positive `base` → 0 (nothing to scale). Non-finite/non-positive `regimeBias` falls back
    /// to a neutral 1.0× (no regime adjustment) rather than propagating a garbage multiplier. Pure
    /// + deterministic; NOT called from advise()/suggestedWeight() — callers opt in explicitly.
    nonisolated static func scaledRiskFraction(base: Double = 0.01, conviction: Double,
                                               regimeBias: Double) -> Double {
        guard base.isFinite, base > 0 else { return 0 }
        let c = conviction.isFinite ? Swift.max(0, Swift.min(1, conviction)) : 0
        let bias = (regimeBias.isFinite && regimeBias > 0) ? regimeBias : 1.0
        let convictionMultiplier = Swift.min(1.5, 0.5 + c)
        let raw = base * convictionMultiplier * bias
        let floor = Swift.min(minRiskFraction, base * 0.5)
        return Swift.max(floor, Swift.min(maxRiskFraction, raw))
    }
}
