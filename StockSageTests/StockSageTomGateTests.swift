import Testing
import Foundation
@testable import StockSage

struct StockSageTomGateTests {
    @Test func turnOfMonthFlagIsEnabledByDefault() {
        TomFlagTestLock.lock.lock()
        defer { TomFlagTestLock.lock.unlock() }
        #expect(StockSageAdvisor.turnOfMonthEnabled == true,
                "The turn-of-month setting starts enabled. The flag does not establish predictive value.")
    }

    @Test func seasonalityBonusIsInertWhenFlagIsOff() {
        TomFlagTestLock.lock.lock()
        defer { TomFlagTestLock.lock.unlock() }
        let saved = StockSageAdvisor.turnOfMonthEnabled
        defer { StockSageAdvisor.turnOfMonthEnabled = saved }
        StockSageAdvisor.turnOfMonthEnabled = false

        let m = StockSageSeasonality.currentMonth()
        let s = MonthlySeasonality(months: (1...12).map { month in
            MonthlySeasonality.MonthStat(month: month,
                                         avgReturn: month == m ? 0.05 : 0,
                                         samples: month == m ? 8 : 0)
        }, years: 8)
        // Flag OFF ⇒ the bonus must be EXACTLY zero even with a strong, reliable month stat.
        #expect(StockSageExpectedValue.seasonalityRankBonus(for: gateIdea("GATE"), seasonality: ["GATE": s]) == 0)
    }

    private func gateIdea(_ symbol: String, action: TradeAdvice.Action = .buy) -> StockSageIdea {
        StockSageIdea(
            symbol: symbol, market: "M", price: 100,
            advice: TradeAdvice(action: action, conviction: 0.8, regime: .bullTrend, rationale: [],
                                stopPrice: action == .sell ? 110 : 90,
                                targetPrice: action == .sell ? 80 : 120,
                                suggestedWeight: 0.05, caveat: "x"),
            spark: [])
    }

    private func monthFixture(mean: Double, std: Double, samples: Int) -> MonthlySeasonality {
        let m = StockSageSeasonality.currentMonth()
        return MonthlySeasonality(months: (1...12).map { month in
            MonthlySeasonality.MonthStat(month: month,
                                         avgReturn: month == m ? mean : 0,
                                         samples: month == m ? samples : 0,
                                         stdDev: month == m ? std : 0)
        }, years: Double(samples))
    }

    @Test func noisyMonthIsGatedToZeroDespitePositiveMean() {
        TomFlagTestLock.lock.lock()
        defer { TomFlagTestLock.lock.unlock() }
        let saved = StockSageAdvisor.turnOfMonthEnabled
        defer { StockSageAdvisor.turnOfMonthEnabled = saved }
        StockSageAdvisor.turnOfMonthEnabled = true
        let s = monthFixture(mean: 0.03, std: 0.09643650760992956, samples: 3)
        #expect(StockSageExpectedValue.seasonalityRankBonus(for: gateIdea("NOISY"),
                                                            seasonality: ["NOISY": s]) == 0)
    }

    @Test func consistentMonthTiltsByTheHandDerivedAmount() {
        TomFlagTestLock.lock.lock()
        defer { TomFlagTestLock.lock.unlock() }
        let saved = StockSageAdvisor.turnOfMonthEnabled
        defer { StockSageAdvisor.turnOfMonthEnabled = saved }
        StockSageAdvisor.turnOfMonthEnabled = true
        // Yearly returns [+10%, +4%, +7%]: mean 0.07, std 0.03 → t = 4.0414… ≥ 1 → tilt fires.
        // Hand-derived bonus: cap(0.07 → 0.03) × reliability(3/5) = 0.018.
        let s = monthFixture(mean: 0.07, std: 0.03, samples: 3)
        let bonus = StockSageExpectedValue.seasonalityRankBonus(for: gateIdea("STEADY"),
                                                                seasonality: ["STEADY": s])
        #expect(abs(bonus - 0.018) < 1e-12)
    }

    @Test func tJustBelowOneIsGated() {
        TomFlagTestLock.lock.lock()
        defer { TomFlagTestLock.lock.unlock() }
        let saved = StockSageAdvisor.turnOfMonthEnabled
        defer { StockSageAdvisor.turnOfMonthEnabled = saved }
        StockSageAdvisor.turnOfMonthEnabled = true
        let s = monthFixture(mean: 0.03, std: 0.0525, samples: 3)
        #expect(StockSageExpectedValue.seasonalityRankBonus(for: gateIdea("EDGE0"),
                                                            seasonality: ["EDGE0": s]) == 0)
    }

    @Test func tJustAboveOnePassesWithTheHandDerivedTilt() {
        TomFlagTestLock.lock.lock()
        defer { TomFlagTestLock.lock.unlock() }
        let saved = StockSageAdvisor.turnOfMonthEnabled
        defer { StockSageAdvisor.turnOfMonthEnabled = saved }
        StockSageAdvisor.turnOfMonthEnabled = true
        let s = monthFixture(mean: 0.03, std: 0.0515, samples: 3)
        let bonus = StockSageExpectedValue.seasonalityRankBonus(for: gateIdea("EDGE1"),
                                                                seasonality: ["EDGE1": s])
        #expect(abs(bonus - 0.018) < 1e-12)
    }

    @Test func sellIdeaOnSeasonallyRisingNameIsPenalizedNotBoosted() {
        TomFlagTestLock.lock.lock()
        defer { TomFlagTestLock.lock.unlock() }
        let saved = StockSageAdvisor.turnOfMonthEnabled
        defer { StockSageAdvisor.turnOfMonthEnabled = saved }
        StockSageAdvisor.turnOfMonthEnabled = true
        // Same reliable up-month as the buy test (t=4.04, buy bonus +0.018) — the SHORT on a
        // seasonally-RISING name must get the mirror-image −0.018, never a boost.
        let s = monthFixture(mean: 0.07, std: 0.03, samples: 3)
        let bonus = StockSageExpectedValue.seasonalityRankBonus(for: gateIdea("SHRT", action: .sell),
                                                                seasonality: ["SHRT": s])
        #expect(abs(bonus - (-0.018)) < 1e-12)
    }

    @Test func neutralActionGetsNoTilt() {
        TomFlagTestLock.lock.lock()
        defer { TomFlagTestLock.lock.unlock() }
        let saved = StockSageAdvisor.turnOfMonthEnabled
        defer { StockSageAdvisor.turnOfMonthEnabled = saved }
        StockSageAdvisor.turnOfMonthEnabled = true
        let s = monthFixture(mean: 0.07, std: 0.03, samples: 3)
        #expect(StockSageExpectedValue.seasonalityRankBonus(for: gateIdea("HOLD", action: .hold),
                                                            seasonality: ["HOLD": s]) == 0)
    }
}
