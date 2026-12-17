import Testing
import Foundation
@testable import StockSage

struct StockSagePerfProbeTests {

    private func syntheticIdeas(count: Int = 2_400, spark: (Int) -> [Double] = { _ in [] }) -> [StockSageIdea] {
        let actions: [TradeAdvice.Action] = [.strongBuy, .buy, .hold, .reduce, .sell]
        let regimes: [TradeAdvice.Regime] = [.bullTrend, .bearTrend, .range]
        // Symbol suffix rotates through equity/Saudi/crypto-shaped tickers so the set
        // isn't monotonically one asset class (mirrors the mixed worldwide universe).
        let suffixes = ["", ".SR", "-USD"]
        return (0..<count).map { i in
            let conviction = Double(i % 100) / 100.0                         // 0.00...0.99 cycling
            let action = actions[i % actions.count]
            let regime = regimes[i % regimes.count]
            let price = 10.0 + Double(i % 500)                               // varied price levels
            let riskDistance = 1.0 + Double(i % 20) * 0.5                    // varied stop distance
            let suffix = suffixes[i % suffixes.count]
            return SageFix.idea("SYM\(i)\(suffix)", conviction: conviction, action: action,
                                regime: regime, rr: 1.5 + Double(i % 5) * 0.5,
                                price: price, riskDistance: riskDistance, spark: spark(i))
        }
    }

    private func allocatorProbeSpark(for i: Int) -> [Double] {
        let firstHalf = (0..<16).map { 100 + Double(($0 + i) % 13) }
        let secondHalf = (0..<16).map { 100 + Double(($0 + 7 * i) % 17) }
        return firstHalf + secondHalf
    }

    @Test func allocatorProbeSparkVariesPerIdea() {
        let s0 = allocatorProbeSpark(for: 0)
        let s1 = allocatorProbeSpark(for: 1)
        let s7 = allocatorProbeSpark(for: 7)
        #expect(s0.count == 32)
        #expect(s0 != s1, "spark must vary by idea index — a shared constant array reintroduces the correlation-clique blowup this fixup exists to prevent")
        #expect(s0 != s7)
        #expect(s1 != s7)
    }

    @Test func rankByVelocityAt2400ScaleIsWithinSanityBound() {
        let ideas = syntheticIdeas()
        #expect(ideas.count == 2_400)

        let clock = ContinuousClock()
        // ×3 to simulate a hover-render worst case (displayedIdeas re-evaluated
        // multiple times per interaction burst).
        let elapsed = clock.measure {
            for _ in 0..<3 {
                _ = StockSageExpectedValue.rankByVelocity(ideas)
            }
        }
        let totalMs = Double(elapsed.components.seconds) * 1_000
            + Double(elapsed.components.attoseconds) / 1e15
        let perSortMs = totalMs / 3

        print("[PERF] rankByVelocity ×3 at n=\(ideas.count): total \(totalMs)ms, per-sort \(perSortMs)ms")

        #expect(totalMs < 5_000)
    }

    private func auxEarnings(for ideas: [StockSageIdea]) -> [String: EarningsProximity] {
        Dictionary(uniqueKeysWithValues: ideas.enumerated().compactMap { i, idea -> (String, EarningsProximity)? in
            guard i % 7 == 0 else { return nil }
            return (idea.symbol.uppercased(), EarningsProximity(daysUntil: 5, severity: .soon))
        })
    }

    private func auxLiquidity(for ideas: [StockSageIdea]) -> [String: LiquidityProfile] {
        // Every 11th idea gets a "thin" liquidity flag — same rationale as earnings above.
        Dictionary(uniqueKeysWithValues: ideas.enumerated().compactMap { i, idea -> (String, LiquidityProfile)? in
            guard i % 11 == 0 else { return nil }
            return (idea.symbol.uppercased(), LiquidityProfile(avgDollarVolume: 500_000, tier: .thin))
        })
    }

    /// Runs the exact fastLane-family call set the verified render-graph enumeration above
    /// lists, with the SAME argument shapes MarketsView passes (ideas, holds, calibration,
    /// regime, earnings, liquidity, trades, account/riskFraction, maxConcurrent/tradingDays
    /// defaults) — one call per render-graph line item, not a synthetic proxy for it.
    private func oneWholeRenderPass(ideas: [StockSageIdea],
                                    trades: [TradeRecord],
                                    earnings: [String: EarningsProximity],
                                    liquidity: [String: LiquidityProfile],
                                    calibration: StockSageConvictionCalibration?) {
        let holds = VelocityHoldDays.defaults
        let account = 10_000.0, riskFraction = 0.01   // sizerAccount/sizerRiskPct's real @AppStorage defaults ("10000"/"1")

        // moneyVelocityCard
        _ = StockSageExpectedValue.summary(ideas, trades: trades, fraction: riskFraction, holds: holds,
                                           regime: nil, earnings: earnings, liquidity: liquidity, calibration: calibration)
        _ = StockSageExpectedValue.fastLaneConcentration(ideas, holds: holds, calibration: calibration,
                                                          earnings: earnings, liquidity: liquidity)
        _ = StockSageExpectedValue.tradingDaysForLane(ideas, holds: holds, calibration: calibration)   // weeklyGrossHelp's inner call

        // bestOpportunityCTA
        _ = StockSageExpectedValue.bestOpportunity(ideas, regime: nil, earnings: earnings, liquidity: liquidity, calibration: calibration)

        // displayedIdeas (default .velocity sort)
        _ = StockSageExpectedValue.rankByVelocity(ideas, holds: holds, earnings: earnings, liquidity: liquidity, calibration: calibration)

        // bestOpportunityCard
        _ = StockSageExpectedValue.bestOpportunity(ideas, regime: nil, earnings: earnings, liquidity: liquidity, calibration: calibration)

        // capitalAllocationCard
        _ = StockSageCapitalAllocator.allocate(ideas: ideas, account: account, calibration: calibration, regime: nil)

        // fastLaneStrip
        let lane = StockSageExpectedValue.fastLane(ideas, holds: holds, calibration: calibration, earnings: earnings, liquidity: liquidity)
        let tradingDays = StockSageExpectedValue.tradingDaysForLane(ideas, holds: holds, calibration: calibration)
        _ = StockSageExpectedValue.expectedWeeklyR(ideas, tradingDays: tradingDays, holds: holds, calibration: calibration)
        _ = StockSageExpectedValue.netExpectedWeeklyR(ideas, tradingDays: tradingDays, holds: holds, calibration: calibration,
                                                       earnings: earnings, liquidity: liquidity)
        _ = StockSageExpectedValue.fastLaneConcentration(ideas, holds: holds, calibration: calibration,
                                                          earnings: earnings, liquidity: liquidity)
        _ = StockSageExpectedValue.tradingDaysForLane(ideas, holds: holds, calibration: calibration)   // weeklyGrossHelp's inner call

        // todaysActionsCard
        _ = StockSageTodayPlan.rankedActions(ideas, account: account, riskFraction: riskFraction, holds: holds,
                                             calibration: calibration, earnings: earnings, liquidity: liquidity)
        _ = lane   // silence unused-if-nothing-below-reads-it warnings in a future edit
    }

    private func oneWholeRenderPassDeduped(ideas: [StockSageIdea],
                                           trades: [TradeRecord],
                                           earnings: [String: EarningsProximity],
                                           liquidity: [String: LiquidityProfile],
                                           calibration: StockSageConvictionCalibration?) {
        let holds = VelocityHoldDays.defaults
        let account = 10_000.0, riskFraction = 0.01

        _ = StockSageExpectedValue.summary(ideas, trades: trades, fraction: riskFraction, holds: holds,
                                           regime: nil, earnings: earnings, liquidity: liquidity, calibration: calibration)
        _ = StockSageExpectedValue.fastLaneConcentration(ideas, holds: holds, calibration: calibration,
                                                          earnings: earnings, liquidity: liquidity)
        _ = StockSageExpectedValue.tradingDaysForLane(ideas, holds: holds, calibration: calibration)

        // bestOpportunityCTA
        _ = StockSageExpectedValue.bestOpportunity(ideas, regime: nil, earnings: earnings, liquidity: liquidity, calibration: calibration)

        // displayedIdeas (default .velocity sort) — unchanged, no shared-arg duplicate elsewhere.
        _ = StockSageExpectedValue.rankByVelocity(ideas, holds: holds, earnings: earnings, liquidity: liquidity, calibration: calibration)

        // bestOpportunityCard
        _ = StockSageExpectedValue.bestOpportunity(ideas, regime: nil, earnings: earnings, liquidity: liquidity, calibration: calibration)

        // capitalAllocationCard
        _ = StockSageCapitalAllocator.allocate(ideas: ideas, account: account, calibration: calibration, regime: nil)

        let lane = StockSageExpectedValue.fastLane(ideas, holds: holds, calibration: calibration, earnings: earnings, liquidity: liquidity)
        let tradingDays = StockSageExpectedValue.tradingDaysForLane(lane: lane)
        _ = StockSageExpectedValue.expectedWeeklyR(ideas, tradingDays: tradingDays, holds: holds, calibration: calibration)
        _ = StockSageExpectedValue.netExpectedWeeklyR(lane: lane, ideas: ideas, tradingDays: tradingDays, holds: holds, calibration: calibration,
                                                       earnings: earnings, liquidity: liquidity)
        _ = StockSageExpectedValue.fastLaneConcentration(lane: lane)

        _ = StockSageTodayPlan.rankedActions(ideas, account: account, riskFraction: riskFraction, holds: holds,
                                             calibration: calibration, earnings: earnings, liquidity: liquidity)
    }

    @Test func wholeRenderEquivalentAt2400ScaleColdStart() {
        let ideas = syntheticIdeas(spark: allocatorProbeSpark)
        #expect(ideas.count == 2_400)
        let clock = ContinuousClock()
        // Cold-start defaults: empty trades, nil calibration — mirrors journal.trades == []
        // and store.convictionCalibration == nil before any backtest has run.
        let beforeElapsed = clock.measure {
            for _ in 0..<3 {
                oneWholeRenderPass(ideas: ideas, trades: [], earnings: [:], liquidity: [:], calibration: nil)
            }
        }
        let afterElapsed = clock.measure {
            for _ in 0..<3 {
                oneWholeRenderPassDeduped(ideas: ideas, trades: [], earnings: [:], liquidity: [:], calibration: nil)
            }
        }
        let beforeMs = Double(beforeElapsed.components.seconds) * 1_000 + Double(beforeElapsed.components.attoseconds) / 1e15
        let afterMs = Double(afterElapsed.components.seconds) * 1_000 + Double(afterElapsed.components.attoseconds) / 1e15
        print("[PERF] whole-render-equivalent BEFORE dedupe (cold-start) ×3 at n=\(ideas.count): total \(beforeMs)ms, per-invalidation \(beforeMs / 3)ms")
        print("[PERF] whole-render-equivalent AFTER dedupe (cold-start) ×3 at n=\(ideas.count): total \(afterMs)ms, per-invalidation \(afterMs / 3)ms")
        // Generous sanity bound (brief: <20s), not a timing pin.
        #expect(beforeMs < 20_000)
        #expect(afterMs < 20_000)
    }

    @Test func wholeRenderEquivalentAt2400ScaleWithEarningsAndLiquidity() {
        // Real spark — see wholeRenderEquivalentAt2400ScaleColdStart above.
        let ideas = syntheticIdeas(spark: allocatorProbeSpark)
        #expect(ideas.count == 2_400)
        let earnings = auxEarnings(for: ideas)
        let liquidity = auxLiquidity(for: ideas)
        #expect(!earnings.isEmpty && !liquidity.isEmpty)   // hard count first — never a silently-empty aux fixture
        let clock = ContinuousClock()
        let beforeElapsed = clock.measure {
            for _ in 0..<3 {
                oneWholeRenderPass(ideas: ideas, trades: [], earnings: earnings, liquidity: liquidity, calibration: nil)
            }
        }
        let afterElapsed = clock.measure {
            for _ in 0..<3 {
                oneWholeRenderPassDeduped(ideas: ideas, trades: [], earnings: earnings, liquidity: liquidity, calibration: nil)
            }
        }
        let beforeMs = Double(beforeElapsed.components.seconds) * 1_000 + Double(beforeElapsed.components.attoseconds) / 1e15
        let afterMs = Double(afterElapsed.components.seconds) * 1_000 + Double(afterElapsed.components.attoseconds) / 1e15
        print("[PERF] whole-render-equivalent BEFORE dedupe (earnings+liquidity-aware) ×3 at n=\(ideas.count): total \(beforeMs)ms, per-invalidation \(beforeMs / 3)ms")
        print("[PERF] whole-render-equivalent AFTER dedupe (earnings+liquidity-aware) ×3 at n=\(ideas.count): total \(afterMs)ms, per-invalidation \(afterMs / 3)ms")
        #expect(beforeMs < 20_000)
        #expect(afterMs < 20_000)
    }

    @Test func dedupedFastLaneFamilyMatchesDirectCallsAt2400Scale() {
        let ideas = syntheticIdeas()
        let holds = VelocityHoldDays.defaults
        for (label, earnings, liquidity) in [("cold-start", [String: EarningsProximity](), [String: LiquidityProfile]()),
                                              ("earnings+liquidity", auxEarnings(for: ideas), auxLiquidity(for: ideas))] {
            let lane = StockSageExpectedValue.fastLane(ideas, holds: holds, calibration: nil, earnings: earnings, liquidity: liquidity)
            #expect(!lane.isEmpty, "fixture must produce a non-empty fast lane for \(label) — else this proves nothing")

            let plainLane = StockSageExpectedValue.fastLane(ideas, holds: holds, calibration: nil)
            let directDays = StockSageExpectedValue.tradingDaysForLane(ideas, holds: holds, calibration: nil)
            let dedupedDays = StockSageExpectedValue.tradingDaysForLane(lane: plainLane)
            #expect(directDays == dedupedDays, "tradingDaysForLane mismatch for \(label)")

            let directWk = StockSageExpectedValue.expectedWeeklyR(ideas, tradingDays: directDays, holds: holds, calibration: nil)
            let dedupedWk = StockSageExpectedValue.expectedWeeklyR(lane: plainLane, ideas: ideas, tradingDays: directDays, holds: holds, calibration: nil)
            #expect(directWk == dedupedWk, "expectedWeeklyR mismatch for \(label)")

            let directNetWk = StockSageExpectedValue.netExpectedWeeklyR(ideas, tradingDays: directDays, holds: holds, calibration: nil, earnings: earnings, liquidity: liquidity)
            let dedupedNetWk = StockSageExpectedValue.netExpectedWeeklyR(lane: lane, ideas: ideas, tradingDays: directDays, holds: holds, calibration: nil, earnings: earnings, liquidity: liquidity)
            #expect(directNetWk == dedupedNetWk, "netExpectedWeeklyR mismatch for \(label)")

            let directConc = StockSageExpectedValue.fastLaneConcentration(ideas, holds: holds, calibration: nil, earnings: earnings, liquidity: liquidity)
            let dedupedConc = StockSageExpectedValue.fastLaneConcentration(lane: lane)
            #expect(directConc == dedupedConc, "fastLaneConcentration mismatch for \(label)")
        }
    }

    @Test func expectedWeeklyRLaneOverloadMatchesHandDerivedPin() {
        let ideas = [
            SageFix.idea("AAA", conviction: 0.90, action: .buy, regime: .bullTrend, rr: 2.0, price: 100.0, riskDistance: 10.0),
            SageFix.idea("BBB", conviction: 0.70, action: .buy, regime: .bullTrend, rr: 2.0, price: 100.0, riskDistance: 10.0),
            SageFix.idea("CCC", conviction: 0.50, action: .buy, regime: .bullTrend, rr: 2.0, price: 100.0, riskDistance: 10.0),
        ]
        let holds = VelocityHoldDays.defaults
        let lane = StockSageExpectedValue.fastLane(ideas, holds: holds, calibration: nil)
        #expect(lane.map(\.symbol) == ["AAA", "BBB", "CCC"], "fixture's fastLane order must match the hand derivation's assumed order — else the pin below proves nothing")

        let conc = StockSageExpectedValue.fastLaneConcentration(lane: lane)
        #expect(conc?.isConcentrated == true, "fixture must hit the 0.70-concentration-haircut case per the hand derivation")

        let tradingDays = StockSageExpectedValue.tradingDaysForLane(lane: lane)
        #expect(tradingDays == 5.0, "hand-derived tradingDays mismatch")

        let wk = StockSageExpectedValue.expectedWeeklyR(lane: lane, ideas: ideas, tradingDays: tradingDays, holds: holds, calibration: nil)
        let expected = 0.466375  // hand-derived above: 0.13325 * 5.0 * 0.70
        #expect(wk != nil)
        #expect(abs((wk ?? 0) - expected) < 1e-9, "expectedWeeklyR(lane:) diverged from the hand-derived pin: got \(String(describing: wk)), expected \(expected)")
    }
}
