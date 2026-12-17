import Testing
import Foundation
@testable import StockSage


private let _parityEPS: Double = 1e-6

private func _nearestPriorBenchmarkCloses(symbolDates: [Date],
                                           benchDates: [Date],
                                           benchCloses: [Double]) -> [Double]? {
    guard let symbolLastDate = symbolDates.last else { return nil }
    var bj = -1
    for j in 0..<benchDates.count {
        if benchDates[j] <= symbolLastDate { bj = j } else { break }
    }
    guard bj >= 0 else { return nil }
    return Array(benchCloses[0...bj])
}

// Eps-tolerant optional equality: both nil OR both present within _parityEPS.
private func _optNearlyEqual(_ a: Double?, _ b: Double?) -> Bool {
    switch (a, b) {
    case (.none, .none): return true
    case (.some(let x), .some(let y)): return abs(x - y) < _parityEPS
    default: return false
    }
}

struct StockSageBacktestParityTests {


    @Test func parityBuildIdeasMatchesRunTradesAtFinalBar() {
        let bars = 130
        let h = SageFix.history(.cleanUptrend, bars: bars)
        // A DIFFERENT slope ensures RS is non-zero and exercises the benchmark term.
        let g = SageFix.history(.approaching52wHigh, bars: bars)

        // PATH A: the buildIdeas overload (live-advice path)
        let pathA = StockSageAdvisor.advise(history: h, benchmark: g)

        // PATH B: reconstruct exactly what runTrades does at bar i = n-1 (the final decision bar)
        let n = h.closes.count
        // Volumes gate: same as runTrades' `volumesAligned = history.volumes.count == n`
        let volB: [Double]? = (h.volumes.count == n) ? h.volumes : nil
        // Date-aligned benchmark via the nearest-prior rule (same as runTrades' bj pointer).
        // With g.dates.last == h.dates.last, this returns the full g.closes.
        let benchB: [Double]? = _nearestPriorBenchmarkCloses(symbolDates: h.dates,
                                                              benchDates: g.dates,
                                                              benchCloses: g.closes)
        let pathB = StockSageAdvisor.advise(closes: h.closes,
                                             highs: h.highs,
                                             lows: h.lows,
                                             volumes: volB,
                                             benchmarkCloses: benchB)

        // Parity assertions (eps = 1e-6):
        #expect(pathA.action == pathB.action,
                "PARITY FAIL: action \(pathA.action.rawValue) != \(pathB.action.rawValue) — buildIdeas/runTrades diverged")
        #expect(abs(pathA.conviction - pathB.conviction) < _parityEPS,
                "PARITY FAIL: conviction \(pathA.conviction) != \(pathB.conviction) — check volumes/benchmark alignment in runTrades")
        #expect(abs(pathA.suggestedWeight - pathB.suggestedWeight) < _parityEPS,
                "PARITY FAIL: suggestedWeight \(pathA.suggestedWeight) != \(pathB.suggestedWeight)")
        #expect(_optNearlyEqual(pathA.stopPrice, pathB.stopPrice) == true,
                "PARITY FAIL: stopPrice \(String(describing: pathA.stopPrice)) != \(String(describing: pathB.stopPrice))")
        #expect(_optNearlyEqual(pathA.targetPrice, pathB.targetPrice) == true,
                "PARITY FAIL: targetPrice \(String(describing: pathA.targetPrice)) != \(String(describing: pathB.targetPrice))")

        // Explicit non-nil guard: a clean uptrend at 130 bars is buy-family with ATR stop available.
        // If both stop/target were nil, the _optNearlyEqual assertions above would pass vacuously.
        let isBuy = pathA.action == .buy || pathA.action == .strongBuy
        #expect(isBuy,
                "Fixture sanity: cleanUptrend(130) must produce a buy-family action (stop/target non-nil guard)")
        #expect(pathA.stopPrice != nil,
                "Fixture sanity: buy-family on cleanUptrend(130) must have a non-nil stopPrice")
        #expect(pathA.targetPrice != nil,
                "Fixture sanity: buy-family on cleanUptrend(130) must have a non-nil targetPrice")

        // Sanity: nearestPriorBenchmarkCloses with equal last dates returns the full benchmark
        // (bj == n-1). Verify the alignment is exact — this is the precise contract under test.
        #expect(benchB?.count == g.closes.count,
                "Alignment sanity: equal last dates ⇒ nearestPrior returns full g.closes (bj = n-1)")
        #expect(benchB != nil, "Alignment sanity: benchmark prefix must be non-nil")
        _ = n   // suppress unused-variable warning
    }


    @Test func negativeControl_volumeInputIsInert() {
        let bars = 130
        // Use cleanUptrend closes/highs/lows for a buy signal.
        let h = SageFix.history(.cleanUptrend, bars: bars)
        let c  = h.closes
        let hi = h.highs
        let lo = h.lows

        // Thin-recent volumes: prior 127 bars = 1_000_000, last 3 bars = 1.0
        var thinVolumes = Array(repeating: 1_000_000.0, count: bars)
        thinVolumes[bars - 1] = 1.0
        thinVolumes[bars - 2] = 1.0
        thinVolumes[bars - 3] = 1.0

        let withThinVol = StockSageAdvisor.advise(closes: c, highs: hi, lows: lo,
                                                  volumes: thinVolumes, benchmarkCloses: nil)
        let withFullVol = StockSageAdvisor.advise(closes: c, highs: hi, lows: lo,
                                                  volumes: h.volumes, benchmarkCloses: nil)

        // Volume is inert: thin-recent vs full volumes MUST produce identical conviction.
        #expect(abs(withThinVol.conviction - withFullVol.conviction) < _parityEPS,
                "VOLUME INERT: thin-recent vs full volumes must produce identical conviction — volume term was removed (parsimony cut 2026-06-27); if this fails, the term was re-added")
    }


    @Test func negativeControl_benchmarkTermIsLive() {
        let bars = 130
        let h = SageFix.history(.cleanUptrend, bars: bars)
        let g = SageFix.history(.approaching52wHigh, bars: bars)

        let offWithBench = StockSageAdvisor.advise(closes: h.closes, highs: h.highs, lows: h.lows,
                                                   volumes: h.volumes, benchmarkCloses: g.closes)
        let offNoBench   = StockSageAdvisor.advise(closes: h.closes, highs: h.highs, lows: h.lows,
                                                   volumes: h.volumes, benchmarkCloses: nil)
        #expect(abs(offWithBench.conviction - offNoBench.conviction) < _parityEPS,
                "RS INERT WHEN OFF: with-benchmark vs no-benchmark must match while relativeStrengthEnabled=false (parsimony cut 2026-06-27); if this differs, the RS block leaked past its flag")

        // (B) PRESERVED & FUNCTIONAL WHEN RE-ENABLED: flipping the flag on must restore the
        // exact prior RS behavior — benchmark NOW changes conviction by > 1e-9. Reset in a
        // defer so a failure can't leave the flag set for other (serially-run) tests.
        StockSageAdvisor.relativeStrengthEnabled = true
        defer { StockSageAdvisor.relativeStrengthEnabled = false }
        let onWithBench = StockSageAdvisor.advise(closes: h.closes, highs: h.highs, lows: h.lows,
                                                  volumes: h.volumes, benchmarkCloses: g.closes)
        let onNoBench   = StockSageAdvisor.advise(closes: h.closes, highs: h.highs, lows: h.lows,
                                                  volumes: h.volumes, benchmarkCloses: nil)
        #expect(abs(onWithBench.conviction - onNoBench.conviction) > 1e-9,
                "RS FUNCTIONAL WHEN ON: with relativeStrengthEnabled=true, with-benchmark vs no-benchmark must differ at 130 bars — the preserved RS term must still fire when re-enabled")

        // Sanity: the benchmark at 130 bars is sufficient for RS (> 126 bars) regardless of flag.
        let rsCheck = StockSageIndicators.relativeStrength(symbolCloses: h.closes,
                                                           benchmarkCloses: g.closes)
        #expect(rsCheck != nil,
                "RS sanity: 130-bar fixture must produce a non-nil RS (closes.count 130 > period 126)")
    }
}
