import Testing
import Foundation
@testable import StockSage


@Suite("Gemini-report invariant locks")
struct GeminiReportInvariantsTests {

    // MARK: item 3 — kurtosis convention (report claimed excess-vs-raw mismatch)

    @Test("moments() returns RAW kurtosis — the (γ4−1)/4 consumer's expected convention")
    func momentsRawKurtosisConvention() throws {
        let m = try #require(StockSageDeflatedSharpe.moments([-1, 0, 0, 1]))
        #expect(abs(m.kurtosis - 2.0) < 1e-12)
        #expect(abs(m.skew) < 1e-12)
    }

    @Test("PSR at normal-sample moments matches the hand-derived Bailey denominator")
    func psrDenominatorUsesRawKurtosis() {
        let p = StockSageDeflatedSharpe.probabilisticSharpe(observedSharpe: 1, nTrades: 2,
                                                            skew: 0, kurtosis: 5)
        #expect(abs(p - 0.7602499389) < 1e-6)
    }

    // MARK: item 7 — NetEdge cap order (report claimed cap-first leaks negative-edge trades)

    @Test("cap-first can never pass a trade that friction-first would block")
    func capOrderNeverLeaksNegativeEdge() {
        // cappedGrossReward ≤ grossReward ⟹ netReward(capped) ≤ netReward(uncapped),
        // so a negative uncapped expectancy forces a negative capped expectancy — the
        // claimed leak is impossible. Property-checked over a broad grid including the
        // degenerate hair-thin stop that motivated the 50:1 cap.
        for (entry, stop, target) in [(100.0, 99.99, 110.0), (100.0, 95.0, 101.0),
                                      (100.0, 99.5, 100.6), (50.0, 49.9, 50.2),
                                      (10.0, 9.99, 10.05)] {
            for winProb in [0.05, 0.2, 0.4, 0.6] {
                guard let e = StockSageNetEdge.evaluate(entry: entry, stop: stop, target: target,
                                                        spreadBps: 8, slippageBps: 5,
                                                        winProb: winProb),
                      let netExp = e.netExpectancyR else { continue }
                let grossRisk = abs(entry - stop)
                let grossReward = e.grossRR * grossRisk
                let cost = e.costPerShare
                // friction-first (uncapped) expectancy per the report's proposed order:
                let uncappedNet = (winProb * (grossReward - cost)
                                   - (1 - winProb) * (grossRisk + cost)) / grossRisk
                if uncappedNet < 0 {
                    #expect(netExp < 0,
                            "cap-first passed a trade friction-first blocks: \(entry)/\(stop)/\(target) p=\(winProb)")
                }
            }
        }
    }


    @Test("nil marketTime is STALE — fail-closed alert gating")
    func nilMarketTimeIsStale() {
        #expect(StockSageQuoteFreshness.isStale(symbol: "AAPL", marketTime: nil) == true)
        // fresh timestamps still pass
        #expect(StockSageQuoteFreshness.isStale(symbol: "AAPL", marketTime: Date()) == false)
        // materially old equity close still stale
        #expect(StockSageQuoteFreshness.isStale(symbol: "AAPL",
                                                marketTime: Date(timeIntervalSinceNow: -60 * 3600)) == true)
    }
}
