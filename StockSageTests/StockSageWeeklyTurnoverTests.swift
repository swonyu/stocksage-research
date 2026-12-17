import Testing
@testable import StockSage


struct StockSageWeeklyTurnoverTests {
    typealias EV = StockSageExpectedValue

    private func idea(_ symbol: String, conviction: Double = 0.9) -> StockSageIdea {
        StockSageIdea(symbol: symbol, market: "M", price: 100,
                      advice: TradeAdvice(action: .buy, conviction: conviction, regime: .bullTrend,
                                          rationale: [], stopPrice: 90, targetPrice: 130,
                                          suggestedWeight: 0.05, caveat: "x"),
                      spark: [])
    }

    @Test func twoEquitySlotsSumTheirWeeklyCycles() {
        // derive_weekly_turnover: 5/12 + 5/12 = 0.8333…
        let trips = EV.assumedWeeklyRoundTrips([idea("AAA"), idea("BBB")], tradingDays: 5)
        #expect(trips != nil && abs(trips! - (5.0 / 12 + 5.0 / 12)) < 1e-9)
    }

    @Test func topThreePrefixExcludesTheWeakestCrypto() {
        let ideas = [idea("AAA-USD"), idea("BBB-USD"), idea("CCC-USD"), idea("DDD-USD", conviction: 0.45)]
        let trips = EV.assumedWeeklyRoundTrips(ideas, maxConcurrent: 3, tradingDays: 5)
        #expect(trips != nil && abs(trips! - 5.0) < 1e-9)
    }

    @Test func noCadenceMeansNilNeverAFabricatedNumber() {
        // FX has no hold (expectedHoldDays nil) → out of the fast lane → nil, not 0.
        #expect(EV.assumedWeeklyRoundTrips([idea("EURUSD=X")], tradingDays: 5) == nil)
        #expect(EV.assumedWeeklyRoundTrips([], tradingDays: 5) == nil)
        #expect(EV.weeklyTurnoverNote([], tradingDays: 5) == nil)
    }

    @Test func noteDisclosesTripCountAndStaysLabelOnly() {
        let note = EV.weeklyTurnoverNote([idea("AAA"), idea("BBB")], tradingDays: 5)
        guard let note else { Issue.record("note should exist for two equity ideas"); return }
        #expect(note.contains("≈0.8 round trips"))            // derive: %.1f of 0.8333
        #expect(note.contains("gross figure excludes"))       // names the exclusion, nets nothing
        #expect(!note.lowercased().contains("guarantee"))
    }
}
