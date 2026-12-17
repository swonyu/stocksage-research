import Foundation

// MARK: - Reward:risk quality
//
// A trade isn't good because the target is far away — it's good because the target
// is far RELATIVE to the stop. Reward:risk = (target−entry) ÷ (entry−stop). The
// number that follows from it is the one that matters: the break-even win-rate,
// 1/(1+RR) — the hit-rate below which the setup loses money no matter how often it
// "works". Pure + tested. A property of the plan, not a probability of winning.

struct RewardRisk: Sendable, Equatable {
    enum Quality: String, Sendable {
        case poor   = "Poor"
        case fair   = "Fair"
        case strong = "Strong"
    }
    let ratio: Double             // reward ÷ risk
    let quality: Quality
    let breakevenWinRate: Double  // 1/(1+ratio): win-rate needed just to break even

    nonisolated var note: String {
        String(format: "R:R %.1f gross — %@; needs a >%.1f%% win-rate just to break even.",
               ratio, quality.rawValue, breakevenWinRate * 100)
    }
}

enum StockSageRewardRisk {
    nonisolated static func assess(entry: Double, stop: Double, target: Double) -> RewardRisk? {
        guard [entry, stop, target].allSatisfy({ $0.isFinite && $0 > 0 }),
              (stop < entry && entry < target) || (target < entry && entry < stop) else { return nil }
        let risk = abs(entry - stop)
        let reward = abs(target - entry)
        guard risk > 0, reward > 0 else { return nil }
        let ratio = reward / risk
        guard ratio.isFinite, ratio > 0 else { return nil }
        let quality: RewardRisk.Quality = ratio >= 2.5 ? .strong : (ratio >= 1.5 ? .fair : .poor)
        return RewardRisk(ratio: ratio, quality: quality, breakevenWinRate: 1 / (1 + ratio))
    }
}
