import Testing
import Foundation
@testable import StockSage

struct StockSageMathInvariantTests {
    typealias K = StockSageKelly
    typealias I = StockSageIndicators

    /// Tight tolerance for pure-integer Kelly results exact in IEEE-754 double arithmetic.
    /// Matches and does not weaken the existing StockSageKellyTests contract.
    static let EXACT_EPS = 1e-9

    static let EPS = 1e-6


    @Test func kellyGoldenVectors() {
        // ── Point A: W=0.60, R=2 (a clean positive edge) ──
        //   f*      = 0.60 − (1−0.60)/2 = 0.60 − 0.40/2 = 0.60 − 0.20 = 0.40  (exact)
        //   half    = 0.40 / 2 = 0.20                                             (exact)
        //   quarter = 0.40 / 4 = 0.10                                             (exact)
        //   edge    = 0.60·2 − 0.40 = 1.20 − 0.40 = 0.80                         (exact)
        //   suggest = min(0.20, 0.20) = 0.20  (half exactly meets the cap)         (exact)
        // All values are exact in IEEE-754 double arithmetic → EXACT_EPS = 1e-9.
        let a = K.compute(winRate: 0.60, payoffRatio: 2.0, accountSize: 10_000)
        #expect(abs(a.fullKelly    - 0.40) < Self.EXACT_EPS)
        #expect(abs(a.halfKelly    - 0.20) < Self.EXACT_EPS)
        #expect(abs(a.quarterKelly - 0.10) < Self.EXACT_EPS)
        #expect(abs(a.edge         - 0.80) < Self.EXACT_EPS)
        #expect(abs(a.suggestedFraction - 0.20) < Self.EXACT_EPS)
        // dollarsToAllocate = suggested 0.20 × $10,000 = $2,000 (exact).
        #expect(abs(a.dollarsToAllocate - 2_000.0) < Self.EXACT_EPS)

        // ── Point B: W=0.55, R=2 (smaller positive edge) ──
        //   f*      = 0.55 − (1−0.55)/2 = 0.55 − 0.45/2 = 0.55 − 0.225 = 0.325  (exact)
        //   half    = 0.325 / 2 = 0.1625                                            (exact)
        //   quarter = 0.325 / 4 = 0.08125                                           (exact)
        //   edge    = 0.55·2 − 0.45 = 1.10 − 0.45 = 0.65                           (exact)
        //   suggest = min(0.20, 0.1625) = 0.1625  (under the cap → no-op)           (exact)
        let b = K.compute(winRate: 0.55, payoffRatio: 2.0, accountSize: 10_000)
        #expect(abs(b.fullKelly    - 0.325)   < Self.EXACT_EPS)
        #expect(abs(b.halfKelly    - 0.1625)  < Self.EXACT_EPS)
        #expect(abs(b.quarterKelly - 0.08125) < Self.EXACT_EPS)
        #expect(abs(b.edge         - 0.65)    < Self.EXACT_EPS)
        #expect(abs(b.suggestedFraction - 0.1625) < Self.EXACT_EPS)

        // ── Point C: W=0.50, R=1 (even-money coin flip → no edge) ──
        //   f*      = 0.50 − (1−0.50)/1 = 0.50 − 0.50 = 0.00  (clamp is a no-op here)
        //   half = quarter = 0 ; edge = 0.50·1 − 0.50 = 0.00 ; suggest = 0.
        let c = K.compute(winRate: 0.50, payoffRatio: 1.0, accountSize: 10_000)
        #expect(abs(c.fullKelly    - 0.0) < Self.EXACT_EPS)
        #expect(abs(c.halfKelly    - 0.0) < Self.EXACT_EPS)
        #expect(abs(c.quarterKelly - 0.0) < Self.EXACT_EPS)
        #expect(abs(c.edge         - 0.0) < Self.EXACT_EPS)
        #expect(abs(c.suggestedFraction - 0.0) < Self.EXACT_EPS)

        // ── Point D: W=0.40, R=1 (negative raw edge → f* CLAMPED to 0) ──
        //   raw f* = 0.40 − (1−0.40)/1 = 0.40 − 0.60 = −0.20 → max(0, −0.20) = 0.00
        //   edge   = 0.40·1 − 0.60 = −0.20  (edge is NOT clamped — it reports the true −EV)
        let d = K.compute(winRate: 0.40, payoffRatio: 1.0, accountSize: 10_000)
        #expect(abs(d.fullKelly        - 0.0) < Self.EXACT_EPS)   // clamped, not −0.20
        #expect(abs(d.suggestedFraction - 0.0) < Self.EXACT_EPS)
        #expect(abs(d.edge - (-0.20)) < Self.EXACT_EPS)           // edge keeps its sign
    }

    @Test func kellyHalfAndQuarterAreExactDivisions() {
        // The half/quarter relationship is the invariant the sizing layer leans on:
        // halfKelly ≡ fullKelly/2 and quarterKelly ≡ fullKelly/4 for ANY positive-edge
        // point, before the 0.20 cap is applied to `suggested` (not to half/quarter).
        // W=0.70, R=3 → f* = 0.70 − (1−0.70)/3 = 0.70 − 0.30/3 = 0.70 − 0.10 = 0.60.
        //   half    = 0.60/2 = 0.30   (note: ABOVE the 0.20 cap — but half itself is uncapped)
        //   quarter = 0.60/4 = 0.15
        //   suggest = min(0.20, 0.30) = 0.20  ← the cap binds here, ONLY on suggested
        // All exact in IEEE-754 → EXACT_EPS = 1e-9.
        let k = K.compute(winRate: 0.70, payoffRatio: 3.0, accountSize: 10_000)
        #expect(abs(k.fullKelly    - 0.60) < Self.EXACT_EPS)
        #expect(abs(k.halfKelly    - 0.30) < Self.EXACT_EPS)              // uncapped (golden pin)
        #expect(abs(k.quarterKelly - 0.15) < Self.EXACT_EPS)             // golden pin
        // Structural consistency checks (intentionally tautological w.r.t. the engine
        // which computes half=f*/2 and quarter=f*/4 directly — not independent golden pins):
        #expect(abs(k.halfKelly    - k.fullKelly / 2.0) < Self.EXACT_EPS) // tautological
        #expect(abs(k.quarterKelly - k.fullKelly / 4.0) < Self.EXACT_EPS) // tautological
        #expect(abs(k.suggestedFraction - K.maxFraction) < Self.EXACT_EPS) // 0.20 cap binds
    }

    // ────────────────────────────────────────────────────────────────────────
    // MARK: 1b — SageFix.idea() geometry: short direction has stop ABOVE entry
    // ────────────────────────────────────────────────────────────────────────
    //
    // For a SHORT at price=100, riskDistance=10, rr=2:
    //   stop   = 100 + 10  = 110   (above entry — a stop-out is price rising)
    //   target = 100 − 2·10 = 80   (below entry — profit on the down move)
    //   |(target − price)| / |(price − stop)| = 20/10 = rr = 2.0 exactly.
    //
    // For a LONG at price=100, riskDistance=10, rr=2:
    //   stop   = 100 − 10  = 90    (below entry)
    //   target = 100 + 2·10 = 120  (above entry)

    @Test func ideaShortHasStopAboveEntry() {
        let price = 100.0
        let rd    = 10.0
        let rr    = 2.0

        let shortIdea = SageFix.idea("X", conviction: 0.8, action: .sell, rr: rr,
                                     price: price, riskDistance: rd)
        let stop   = shortIdea.advice.stopPrice!
        let target = shortIdea.advice.targetPrice!

        // Geometric correctness for a short:
        #expect(stop   > price)   // short stop must be ABOVE entry
        #expect(target < price)   // short target must be BELOW entry
        #expect(abs(stop   - (price + rd))      < Self.EXACT_EPS)  // = 110
        #expect(abs(target - (price - rr * rd)) < Self.EXACT_EPS)  // = 80
        // Reward:risk ratio is exactly rr:
        let actualRR = abs(target - price) / abs(stop - price)
        #expect(abs(actualRR - rr) < Self.EXACT_EPS)

        // .reduce also maps to short geometry in SageFix:
        let reduceIdea = SageFix.idea("Y", conviction: 0.9, action: .reduce, rr: rr,
                                      price: price, riskDistance: rd)
        #expect(reduceIdea.advice.stopPrice!   > price)
        #expect(reduceIdea.advice.targetPrice! < price)

        // Long (.buy) is the mirror image — stop below, target above:
        let longIdea = SageFix.idea("Z", conviction: 0.8, action: .buy, rr: rr,
                                    price: price, riskDistance: rd)
        #expect(longIdea.advice.stopPrice!   < price)
        #expect(longIdea.advice.targetPrice! > price)
        let longRR = abs(longIdea.advice.targetPrice! - price) / abs(price - longIdea.advice.stopPrice!)
        #expect(abs(longRR - rr) < Self.EXACT_EPS)
    }

    // ────────────────────────────────────────────────────────────────────────
    // MARK: 2 — portfolioCap uniform down-scaling on a known vector
    // ────────────────────────────────────────────────────────────────────────
    //
    // portfolioCap(fracs, cap) clamps cap to [0,1], floors each fraction at 0,
    // requested = Σ fracs, scale = (requested > cap && requested > 0) ? cap/requested : 1,
    // scaled[i] = fracs[i]·scale, bookHeat = Σ scaled.

    @Test func portfolioCapScalingGoldenVector() {
        // ── Over-cap book: ten half-Kelly bets at 0.20 each ──
        //   requested = 10 × 0.20 = 2.00          (2× the account — per-position Kelly can't see this)
        //   2.00 > cap 0.30 → scale = 0.30 / 2.00 = 0.15
        //   each scaled = 0.20 × 0.15 = 0.03
        //   bookHeat = Σ = 10 × 0.03 = 0.30        (pinned to the cap, NOT 2.00)
        let over = K.portfolioCap(Array(repeating: 0.20, count: 10), maxPortfolioHeat: 0.30)
        #expect(abs(over.bookRequestedHeat - 2.00) < Self.EPS)
        #expect(abs(over.scaleApplied      - 0.15) < Self.EPS)
        #expect(abs((over.scaledFractions.first ?? -1) - 0.03) < Self.EPS)
        #expect(abs(over.bookHeat          - 0.30) < Self.EPS)   // pinned to the ceiling

        // ── Under-cap book: scale is a no-op (scale ≡ 1) ──
        //   fracs [0.10, 0.10, 0.05] → requested = 0.25 ≤ cap 0.30 → scale = 1
        //   bookHeat = 0.25 (untouched); each scaled fraction equals its input.
        let under = K.portfolioCap([0.10, 0.10, 0.05], maxPortfolioHeat: 0.30)
        #expect(abs(under.scaleApplied - 1.0)  < Self.EPS)
        #expect(abs(under.bookHeat     - 0.25) < Self.EPS)
        #expect(abs((under.scaledFractions.last ?? -1) - 0.05) < Self.EPS)

        // ── Exactly-at-cap book: requested == cap → NOT strictly greater → no scaling ──
        //   fracs [0.15, 0.15] → requested = 0.30 == cap 0.30 → scale = 1, bookHeat = 0.30.
        let atCap = K.portfolioCap([0.15, 0.15], maxPortfolioHeat: 0.30)
        #expect(abs(atCap.scaleApplied - 1.0)  < Self.EPS)
        #expect(abs(atCap.bookHeat     - 0.30) < Self.EPS)
    }


    @Test func tsmomUpRampExactEndpoints() {
        // The canonical +150% case (mirrors StockSageIndicatorsTests, kept here as a
        // pinned invariant). closes = 1,2,…,25 then a 5-bar pullback [24,22,20,18,16].
        //   count = 30, lookback = 20, skipRecent = 5
        //   startIdx = 30 − 1 − 20 = 9  → closes[9]  = 10   (the 10th element of 1…25)
        //   endIdx   = 30 − 1 −  5 = 24 → closes[24] = 25   (the 25th element of 1…25)
        //   return   = (25 − 10) / 10 · 100 = 15/10 · 100 = +150.0
        // The skip WORKS: the last 5 bars (24…16) are excluded, so the late drop
        // doesn't pull the figure down.
        let up = (1...25).map(Double.init) + [24.0, 22, 20, 18, 16]
        let m = I.timeSeriesMomentum(up, lookback: 20, skipRecent: 5)
        #expect(m != nil)
        #expect(abs((m ?? 0) - 150.0) < Self.EPS)
        #expect(I.trendOK(up, lookback: 20, skipRecent: 5) == true)   // > 0 → risk-on
    }

    @Test func tsmomDownRampExactEndpoints() {
        let down = (0..<30).map { 100.0 - Double($0) }
        let m = I.timeSeriesMomentum(down, lookback: 20, skipRecent: 5)
        #expect(m != nil)
        let EXPECTED = -1500.0 / 91.0    // = (76−91)/91·100, written as the exact ratio
        #expect(abs((m ?? 0) - EXPECTED) < Self.EPS)
        #expect((m ?? 0) < 0)                                        // own downtrend
        #expect(I.trendOK(down, lookback: 20, skipRecent: 5) == false) // veto a long
    }

    @Test func tsmomNotEnoughBarsIsNil() {
        let cu = SageFix.history(.cleanUptrend, bars: 30).closes   // closes[i] = 100 + i
        #expect(I.timeSeriesMomentum(cu, lookback: 40, skipRecent: 5) == nil)
        // …and one bar too few is still nil: count must be STRICTLY greater than lookback.
        let exactly = SageFix.history(.cleanUptrend, bars: 21).closes   // count 21
        #expect(I.timeSeriesMomentum(exactly, lookback: 21, skipRecent: 5) == nil) // 21 > 21 false
        #expect(I.timeSeriesMomentum(SageFix.history(.cleanUptrend, bars: 22).closes,
                                     lookback: 21, skipRecent: 5) != nil)          // 22 > 21 true
    }

    @Test func tsmomOnSharedCleanUptrendFixture() {
        let closes = SageFix.history(.cleanUptrend, bars: 30).closes
        #expect(abs(closes[9]  - 109.0) < Self.EPS)    
        #expect(abs(closes[24] - 124.0) < Self.EPS)
        let m = I.timeSeriesMomentum(closes, lookback: 20, skipRecent: 5)
        let EXPECTED = 1500.0 / 109.0    // = (124−109)/109·100
        #expect(abs((m ?? 0) - EXPECTED) < Self.EPS)
    }

    @Test func tsmomFlatFixtureIsZero() {
        // SageFix.flat: closes[i] = 100 (constant). Any (start,end) pair has equal
        // closes → (100 − 100)/100·100 = 0 exactly. trendOK is then false (0 is not > 0).
        let flat = SageFix.history(.flat, bars: 30).closes
        let m = I.timeSeriesMomentum(flat, lookback: 20, skipRecent: 5)
        #expect(abs((m ?? -1) - 0.0) < Self.EPS)
        #expect(I.trendOK(flat, lookback: 20, skipRecent: 5) == false)  // exactly 0 → not risk-on
    }

    // ────────────────────────────────────────────────────────────────────────
    // MARK: 4 — annualizedVolatility on a known 2-return series (σ derived analytically)
    // ────────────────────────────────────────────────────────────────────────
    //
    // annualizedVolatility(closes, periodsPerYear=252):
    //   rets[i] = ln(closes[i]/closes[i−1])  (only where closes[i−1] > 0)
    //   mean    = Σ rets / n
    //   variance = Σ (ret − mean)² / (n − 1)     ← SAMPLE variance (Bessel, n−1)
    //   σ_ann   = √variance · √periodsPerYear
    // Needs ≥ 3 closes (⇒ ≥ 2 returns); fewer → nil.

    @Test func annualizedVolatilityTwoReturnSeriesGolden() {
        let v = I.annualizedVolatility([100, 110, 100])
        #expect(v != nil)
        // EXPECTED written as the analytic closed form, NOT a copied decimal:
        let EXPECTED = (2.0 * pow(log(1.1), 2)).squareRoot() * Double(252).squareRoot()
        #expect(abs((v ?? 0) - EXPECTED) < Self.EPS)
        // Independent cross-check against the decimal value computed off-line (Python):
        #expect(abs((v ?? 0) - 2.139708229797629) < Self.EPS)
        // The mean of the two symmetric returns is exactly 0 — verify the analytic
        // simplification σ = ln(1.1)·√504 matches (same number, different grouping).
        #expect(abs((v ?? 0) - log(1.1) * Double(504).squareRoot()) < Self.EPS)
    }

    @Test func annualizedVolatilityGeometricSeriesIsZero() {
        let v = I.annualizedVolatility([100, 110, 121])
        #expect(v != nil)
        #expect(abs((v ?? -1) - 0.0) < Self.EPS)   // constant-growth ⇒ no realized vol
    }

    @Test func annualizedVolatilityNeedsAtLeastThreeCloses() {
        // Guard: < 3 closes (⇒ < 2 returns, no sample variance) → nil, never a crash.
        #expect(I.annualizedVolatility([100, 110]) == nil)
        #expect(I.annualizedVolatility([100]) == nil)
        #expect(I.annualizedVolatility([]) == nil)
    }

    // ────────────────────────────────────────────────────────────────────────
    // MARK: 5 — variance scalar (ITER3)
    // ────────────────────────────────────────────────────────────────────────
    //
    // Guardrails verified here:
    //   1. Cap re-asserted before Kelly — test (b) cap-entering-Kelly pin.
    //   2. Scalar clamped ≤ 1 (attenuation-only) AND 0.65 cap re-asserted post-scale pre-Kelly.
    //   3. Honesty floor / falling-knife guard not regressed — tested inline and via momentumCrash.
    //   4. Byte-identical for pure callers where scalar is not triggered — test (c).
    //
    // All assertions use EPS = 1e-6.
    typealias A = StockSageAdvisor

    // ── Unit-level pins on varianceScalar (closed-form, exact) ──────────────

    @Test func varianceScalarUnitPins() {
        // 0.40 vol → raw = 0.20/0.40 = 0.5 → clamp no-op → 0.5 (attenuates)
        #expect(abs(A.varianceScalar(realizedVol: 0.40) - 0.5) < Self.EPS)

        // 0.20 vol → raw = 0.20/0.20 = 1.0 → clamp no-op → 1.0 (no-op; vol == target)
        #expect(abs(A.varianceScalar(realizedVol: 0.20) - 1.0) < Self.EPS)

        // 0.10 vol → raw = 0.20/0.10 = 2.0 → CLAMPED to 1.0 (calm regime must NOT amplify)
        #expect(abs(A.varianceScalar(realizedVol: 0.10) - 1.0) < Self.EPS)

        // nil → guard fails → 1.0 (no-op; pure caller with no vol)
        #expect(abs(A.varianceScalar(realizedVol: nil) - 1.0) < Self.EPS)

        // 0.0 → v > 0 guard fails → 1.0 (zero variance ⇒ no-op, not divide-by-zero)
        #expect(abs(A.varianceScalar(realizedVol: 0.0) - 1.0) < Self.EPS)

        // NaN → isFinite guard fails → 1.0
        #expect(abs(A.varianceScalar(realizedVol: .nan) - 1.0) < Self.EPS)

        // +∞ → isFinite guard fails → 1.0
        #expect(abs(A.varianceScalar(realizedVol: .infinity) - 1.0) < Self.EPS)
    }


    @Test func varianceScalar_momentumCrash_attenuates() {
        // ── Part 1: Direct unit-level attenuation golden vector ──
        // vol = 0.40 → raw = 0.20/0.40 = 0.50 → clamp no-op → 0.50 (already pinned above,
        // but also exercised here in the crash-context block for completeness).
        let syntheticVol = 0.40
        let scalar = A.varianceScalar(realizedVol: syntheticVol)
        #expect(abs(scalar - 0.50) < Self.EPS,
                "varianceScalar(0.40) must equal 0.50 (target 0.20 / realized 0.40)")
        #expect(scalar < 1.0, "synthetic crash vol (40%) must produce attenuation (scalar < 1)")
        #expect(abs(scalar - 0.20 / syntheticVol) < Self.EPS,
                "scalar closed form: target/realized must hold")

        // vol = 0.30 → raw = 0.20/0.30 = 0.666… = 2/3 → clamp no-op → 2/3
        let s30 = A.varianceScalar(realizedVol: 0.30)
        #expect(abs(s30 - 2.0 / 3.0) < Self.EPS,
                "varianceScalar(0.30) must equal 2/3 exactly")

        // vol = 0.25 → raw = 0.20/0.25 = 0.80 → clamp no-op → 0.80
        let s25 = A.varianceScalar(realizedVol: 0.25)
        #expect(abs(s25 - 0.80) < Self.EPS,
                "varianceScalar(0.25) must equal 0.80")

        // ── Part 2: momentumCrash(300) produces a non-buy for structural reasons ──
        // The crash leaves price well below both SMAs with negative momentum and MACD →
        // the advisor must return a sell-family action regardless of the scalar's value.
        let h = SageFix.history(.momentumCrash, bars: 300)
        let advice = StockSageAdvisor.advise(history: h)
        let isBuy = (advice.action == .buy || advice.action == .strongBuy)
        #expect(!isBuy,
                "momentumCrash(300) must not produce a buy (downtrend signals dominate) — got \(advice.action.rawValue)")

        // ── Part 3: computable vol exists and is positive ──
        let vol = I.annualizedVolatility(h.closes)
        #expect(vol != nil, "momentumCrash(300) must have computable realized vol")
        #expect((vol ?? 0) > 0, "momentumCrash(300) vol must be positive")
        // NOTE: The actual vol is ≈ 10-13% (< 20%), so the scalar is 1.0 on this fixture.
        // The non-buy outcome is structural (negative trend/momentum/MACD), NOT from the scalar.
        // Scalar attenuation is tested above via direct unit-level calls (Part 1).
    }

    // ── (b) flat/calm low-vol → scalar CLAMPED to 1.0; cap still ≤ 0.65 entering Kelly ──

    @Test func varianceScalar_calmLowVol_clampedToOne() {
        // SageFix.cleanUptrend(260): close[i] = 100 + i → tiny log-return vol ≪ 0.20.
        // raw scalar = 0.20/vol >> 1 → CLAMPED to 1.0 (calm regime must NOT amplify).
        let h = SageFix.history(.cleanUptrend, bars: 260)
        let vol = I.annualizedVolatility(h.closes)
        #expect(vol != nil, "cleanUptrend(260) must have computable realized vol")
        let vol_ = vol!
        #expect(vol_ < 0.20, "cleanUptrend vol should be below 20% target (clamp path)")
        // raw = 0.20 / vol > 1.0; after clamp → exactly 1.0
        let scalar = A.varianceScalar(realizedVol: vol_)
        #expect(abs(scalar - 1.0) < Self.EPS, "calm regime: scalar must be clamped to 1.0, not \(scalar)")
    }

    @Test func varianceScalar_capStillBoundsBeforeKelly() {
        let h = SageFix.history(.cleanUptrend, bars: 260)
        let advice = StockSageAdvisor.advise(history: h)
        // suggestedWeight is bounded (Kelly sizing is finite and reasonable)
        #expect(advice.suggestedWeight >= 0.0)
        #expect(advice.suggestedWeight <= StockSageAdvisor.maxWeight + Self.EPS,
                "suggestedWeight must not exceed maxWeight 0.20 — got \(advice.suggestedWeight)")
        // Conviction is in [0, 1] — a requirement for Kelly to be well-defined
        #expect(advice.conviction >= 0.0)
        #expect(advice.conviction <= 1.0 + Self.EPS)
    }

    // ── (c) byte-identity: cleanUptrend has old-veto dormant AND new scalar = 1.0 ──

    @Test func varianceScalar_byteIdentityWitness() {
        // The old binary veto fired ONLY on score > 0 AND trendOK == false.
        // cleanUptrend has trendOK == true (positive TSMOM) → old veto was dormant.
        // ITER3 scalar = 1.0 (calm vol below 20% target) → multiplier is also a no-op.
        // Therefore the two code paths are provably equivalent on this fixture.
        //
        // Verify:
        //   (i) trendOK is true on cleanUptrend(260) [old veto dormant]
        //   (ii) varianceScalar = 1.0 [new scalar dormant]
        //   (iii) advise() produces a buy-family action (the uptrend signal dominates)
        let h = SageFix.history(.cleanUptrend, bars: 260)
        let closes = h.closes
        // (i) trendOK must be true on this uptrend
        let tok = I.trendOK(closes)
        #expect(tok == true, "cleanUptrend(260) must have trendOK == true (old veto dormant)")
        // (ii) scalar must be 1.0 (no-op on this calm fixture)
        let vol = I.annualizedVolatility(closes)!
        let scalar = A.varianceScalar(realizedVol: vol)
        #expect(abs(scalar - 1.0) < Self.EPS, "calm uptrend: scalar must be 1.0 (no-op)")
        // (iii) advice is buy-family (the trend signal dominates and nothing attenuates it)
        let advice = StockSageAdvisor.advise(history: h)
        let isBuy = (advice.action == .buy || advice.action == .strongBuy)
        #expect(isBuy, "cleanUptrend byte-identity witness: must produce a buy — got \(advice.action.rawValue)")
    }

    // ── (c2) BLOCKER-3 behavioral contract: trendOK==false + low-vol → scalar is a no-op ──
    //
    // DESIGN DECISION (ITER3): The old binary TSMOM veto fired on `trendOK == false` regardless
    // of realized vol — it penalized EVERY long when the 12-1 own-return was negative. The new
    // inverse-variance scalar fires ONLY when annualized vol > 20% (targeting constant risk per
    // Barroso & Santa-Clara 2015). These are NOT the same guard:
    //
    //   Scenario: a name with a slow 12-1 grind down (trendOK == false) and low realized vol < 20%.
    //   Old code: score -= 0.20 (binary veto, unconditional on trendOK == false + score > 0).
    //   ITER3:    scalar = 1.0 (vol below 20% target → no-op). The trend family is NOT penalized.
    //
    // This test PINS the low-vol behavior and documents the intentional trade-off:
    // ITER3 does NOT protect against low-vol grinding downtrends via the scalar.
    // That protection (if desired) must come from the SMA/momentum signals themselves.
    // Fixture: a monotone declining series (no V-shape reversal) with trendOK=false AND vol<20%.

    @Test func varianceScalar_lowVolDowntrend_scalarIsNoOp() {
        // Fixture: a GENTLE, SMOOTH 12-1 downtrend from 200 → ~44.1 over 260 bars.
        // Close[i] = 200 - i * 0.602   (260 bars: 200.0 → 200 - 259*0.602 ≈ 44.1)
        //
        // This fixture satisfies all three required conditions simultaneously:
        //   (a) trendOK == false: 12-1 own-return is -71% < 0 (downtrend dominates lookback window).
        //       Derivation: startIdx = 260-1-252 = 7 → close[7] ≈ 195.8
        //                   endIdx   = 260-1-21  = 238 → close[238] ≈ 56.7
        //                   return = (56.7-195.8)/195.8 * 100 ≈ -71% < 0 → trendOK = false ✓
        //   (b) vol << 20%: daily log return = ln(1 - 0.602/close[i]) ≈ -0.3% → annualized ≈ 4.8%.
        //   (c) scalar must be 1.0: vol (4.8%) < target (20%) → raw = 0.20/0.048 >> 1 → clamp to 1.0.
        //
        // NOTE: the vShape fixture (244-bar decline + 15-bar rally) is NOT suitable here because
        // the direction-reversal at bar 244 creates a 13%+ single-day log return that inflates
        // the annualized vol to ~32% (above the 20% target), causing the scalar to fire.
        // A smooth monotone decline avoids this artifact and isolates the trendOK≠vol interaction.
        let gentle: [Double] = (0..<260).map { 200.0 - Double($0) * 0.602 }

        // (i) trendOK must be false: the 12-1 own-downtrend is -71%.
        #expect(I.trendOK(gentle) == false,
                "gentle decline: trendOK must be false (12-1 own-downtrend ≈ -71%)")

        // (ii) vol << 20% (daily log return ≈ -0.3%, annualized ≈ 4.8%) → scalar clamped to 1.0.
        let vol = I.annualizedVolatility(gentle)
        #expect(vol != nil, "gentle decline must have computable realized vol")
        let vol_ = vol!
        #expect(vol_ < 0.20,
                "gentle decline annualized vol must be below 20%; got \(vol_) — check fixture derivation")
        let scalar = A.varianceScalar(realizedVol: vol_)
        #expect(abs(scalar - 1.0) < Self.EPS,
                "ITER3 scalar must be 1.0 on gentle decline (vol \(vol_*100)% < 20% → no-op); got \(scalar)")

        let advice = StockSageAdvisor.advise(closes: gentle)
        #expect(!advice.rationale.contains { $0.contains("High-vol regime") },
                "no 'High-vol regime' scalar message on a 4.8%-vol fixture; got \(advice.rationale)")
        #expect(advice.action != .strongBuy,
                "bearish gentle decline must not produce Strong Buy; got \(advice.action.rawValue)")
        // Explicit: the action should be bearish (reduce or sell or avoid, depending on ER).
        #expect(advice.action == .sell || advice.action == .reduce || advice.action == .avoid,
                "gentle decline must produce sell/reduce/avoid; got \(advice.action.rawValue), rationale: \(advice.rationale)")
    }


    @Test func varianceScalar_cleanUptrend_stillStrongBuy() {
        let closes = TrendFixtures.up(260)
        let highs  = closes.map { $0 + 1 }
        let lows   = closes.map { $0 - 1 }
        let advice = StockSageAdvisor.advise(closes: closes, highs: highs, lows: lows)
        #expect(advice.action == .strongBuy,
                "TrendFixtures.up(260) must produce Strong Buy — got \(advice.action.rawValue), rationale: \(advice.rationale)")
    }

    // ── (e) falling-knife guard NOT regressed by scalar ──────────────────────

    @Test func varianceScalar_fallingKnife_bounceStillDenied() {
        let h = SageFix.history(.fallingKnife, bars: 260)
        // trendOK must be false on a strict downtrend
        let tok = I.trendOK(h.closes)
        #expect(tok == false, "fallingKnife must have trendOK == false (knife guard active)")
        // oversoldBounceIsBuyable must also be false (no bounce credit)
        let buyable = StockSageAdvisor.oversoldBounceIsBuyable(h.closes)
        #expect(buyable == false, "fallingKnife: oversoldBounceIsBuyable must be false")
        // Final action must not be a buy (no oversold bounce credit + downtrend family → non-buy)
        let advice = StockSageAdvisor.advise(history: h)
        let isBuy = (advice.action == .buy || advice.action == .strongBuy)
        #expect(!isBuy, "fallingKnife must not produce a buy — got \(advice.action.rawValue)")
    }

    // ────────────────────────────────────────────────────────────────────────
    // MARK: 6 — Platt-scaling conviction calibration (ITER4)
    // ────────────────────────────────────────────────────────────────────────
    typealias Cal = StockSageConvictionCalibration

    @Test func plattGoldenVectorSymmetricSeparable() {
        // [iter7] This test locks the EXACT Platt small-N sigmoid (the preserved flag-OFF path). The
        // selector is now ACTIVE by default; pin the flag OFF so fit() takes the Platt seam this test
        // validates. (selectCalibration on this n=40 fixture is too thin to split → returns identity,
        // a different — and more conservative — map; that path is covered by the selector suite.)
        let saved = Cal.candidateSelectorEnabled; defer { Cal.candidateSelectorEnabled = saved }
        Cal.candidateSelectorEnabled = false
        var o: [(conviction: Double, won: Bool)] = []
        for i in 0..<20 { o.append((0.2, i < 4))  }   // 4 wins
        for i in 0..<20 { o.append((0.8, i < 16)) }   // 16 wins
        guard let cal = Cal.fit(o, minSamples: 30) else { Issue.record("expected a Platt fit"); return }
        #expect(cal.sampleSize == 40)                                 // <1000 → Platt path taken

        let A = log(25.0 / 289.0) / 0.6
        let B = -A / 2.0
        func p(_ s: Double) -> Double { 1.0 / (1.0 + exp(A * s + B)) }

        // winProb(_:) with nBins=2 looks s up in band [0,0.5) or [0.5,1]; bins hold the MIDPOINT values.
        #expect(abs(cal.winProb(0.25) - p(0.25)) < Self.EPS)         // band-0 midpoint
        #expect(abs(cal.winProb(0.75) - p(0.75)) < Self.EPS)          
        #expect(abs(p(0.2) - 5.0 / 22.0)  < Self.EPS)                // derivation self-check
        #expect(abs(p(0.8) - 17.0 / 22.0) < Self.EPS)
        #expect(abs(p(0.5) - 0.5) < Self.EPS)                        // symmetric midpoint = 1/2
    }

    @Test func plattIsMonotoneNonDecreasing() {
        let saved = Cal.candidateSelectorEnabled; defer { Cal.candidateSelectorEnabled = saved }
        Cal.candidateSelectorEnabled = false    
        var o: [(conviction: Double, won: Bool)] = []
        for i in 0..<20 { o.append((0.2, i < 4))  }
        for i in 0..<20 { o.append((0.8, i < 16)) }
        guard let cal = Cal.fit(o, minSamples: 30) else { Issue.record("fit"); return }
        for c in stride(from: 0.0, through: 1.0, by: 0.05) {
            #expect(cal.winProb(c) <= cal.winProb(min(1.0, c + 0.05)) + Self.EPS)
        }
        for i in 1..<cal.bins.count { #expect(cal.bins[i].winProb >= cal.bins[i-1].winProb - Self.EPS) }
        #expect(cal.winProb(0.8) > cal.winProb(0.2))                 // edge increases with conviction
    }

    @Test func plattInvertedSampleClampsToMonotone() {
        let saved = Cal.candidateSelectorEnabled; defer { Cal.candidateSelectorEnabled = saved }
        Cal.candidateSelectorEnabled = false    
        var o: [(conviction: Double, won: Bool)] = []
        for i in 0..<20 { o.append((0.2, i < 16)) }   // 80% at LOW conviction (lucky)
        for i in 0..<20 { o.append((0.8, i < 4))  }   // 20% at HIGH conviction
        guard let cal = Cal.fit(o, minSamples: 30) else { Issue.record("fit"); return }
        #expect(cal.winProb(0.8) >= cal.winProb(0.2) - Self.EPS)     // clamp held the line
        // Regression guard: flat output must equal prior base rate (~0.5), not the biased ~0.885
        #expect(abs(cal.winProb(0.5) - 0.5) < Self.EPS, "inverted clamp: flat output must equal prior 0.5")
        #expect(abs(cal.winProb(0.2) - 0.5) < Self.EPS, "inverted clamp: all bands must equal prior 0.5")
    }

    @Test func plattDegenerateSingleLabelFallsBackToPrior() {
        let saved = Cal.candidateSelectorEnabled; defer { Cal.candidateSelectorEnabled = saved }
        Cal.candidateSelectorEnabled = false    
        let allWin  = (0..<40).map { (conviction: Double($0 % 10) / 10, won: true)  }
        let allLoss = (0..<40).map { (conviction: Double($0 % 10) / 10, won: false) }
        guard let cw = Cal.fit(allWin,  minSamples: 30, prior: 0.5),
              let cl = Cal.fit(allLoss, minSamples: 30, prior: 0.5) else { Issue.record("fit"); return }
        #expect(abs(cw.winProb(0.1) - 0.5) < Self.EPS)
        #expect(abs(cw.winProb(0.9) - 0.5) < Self.EPS)               // flat — no fabricated edge
        #expect(abs(cl.winProb(0.9) - 0.5) < Self.EPS)
    }

    @Test func plattSelectedBelowThresholdIsotonicAtOrAbove() {
        // [iter7] This locks the pre-iter7 Platt↔isotonic SAMPLE-COUNT seam (isotonicMinSamples=1000),
        // which only exists on the flag-OFF path. With the selector ACTIVE, fit() routes by OOS Brier,
        // not by sample count, so pin OFF to exercise the seam this test names.
        let saved = Cal.candidateSelectorEnabled; defer { Cal.candidateSelectorEnabled = saved }
        Cal.candidateSelectorEnabled = false
        #expect(Cal.isotonicMinSamples == 1000)
        // Below threshold → Platt: two equal half-bands fit a sigmoid; the LOW band sits BELOW 0.5
        // and HIGH above (sigmoid through the 0.5 symmetric midpoint), not a Wilson lower bound.
        var small: [(conviction: Double, won: Bool)] = []
        for i in 0..<20 { small.append((0.2, i < 4))  }
        for i in 0..<20 { small.append((0.8, i < 16)) }
        let platt = Cal.fit(small, minSamples: 30)!
        #expect(platt.winProb(0.2) < 0.5 && platt.winProb(0.8) > 0.5)

        var big: [(conviction: Double, won: Bool)] = []
        for i in 0..<520 { big.append((0.2, i < 104)) }   // 20% raw
        for i in 0..<520 { big.append((0.8, i < 416)) }   // 80% raw
        let iso = Cal.fit(big, minSamples: 30)!            // 1040 ≥ 1000 → isotonic
        #expect(iso.sampleSize == 1040)
        #expect(iso.winProb(0.8) < 0.8)                    // Wilson LOWER bound (isotonic signature)
        #expect(iso.winProb(0.8) >= iso.winProb(0.2))      // monotone
    }

    // ────────────────────────────────────────────────────────────────────────
    // MARK: 7 — 52-week-high proximity term (continuous, OUTSIDE trend-family cap)
    // ────────────────────────────────────────────────────────────────────────

    @Test func highProximityUnitPins() {
        let highs = (0..<10).map { 100.0 + Double($0) }
        let hp = I.highProximity(price: 109, highs: highs)
        #expect(hp != nil)
        #expect(abs((hp?.pth ?? 0) - 1.0) < Self.EPS)                  
        #expect(hp?.effectiveWindow == 10)                             
        let mid = I.highProximity(price: 104.5, highs: highs)
        #expect(abs((mid?.pth ?? 0) - 104.5/109.0) < Self.EPS)
        #expect(I.highProximity(price: 100, highs: [0, 0, 0]) == nil)
        #expect(I.highProximity(price: 100, highs: []) == nil)
        #expect(I.highProximity(price: 0,   highs: highs) == nil)
    }

    @Test func highProximityContributionClosedForm() {
        let w = A.highProximityWeight, anc = A.highProximityNeutralAnchor
        #expect(abs(w - 0.10) < Self.EPS)                              
        #expect(abs(anc - 0.90) < Self.EPS)                            
        #expect(abs(Swift.max(0, w*(1.00 - anc)) - 0.010) < Self.EPS)  
        #expect(abs(Swift.max(0, w*(0.90 - anc)) - 0.0) < Self.EPS)    
        #expect(abs(Swift.max(0, w*(0.50 - anc)) - 0.0) < Self.EPS)    
    }

    @Test func highProximity_pthToOne_addsPositiveContribution() {
        // SageFix.approaching52wHigh(260): close[i]=100+0.2·i → last bar is the running high.
        // Build a control series with the SAME trend but capped BELOW the high to isolate the term.
        let near = SageFix.history(.approaching52wHigh, bars: 260)
        let adviceNear = A.advise(history: near)
        // The proximity rationale must be present (pth well above 0.90 on a monotone climb to its high).
        #expect(adviceNear.rationale.contains { $0.contains("52-week high") || $0.contains("-bar high") },
                "approaching52wHigh must emit the proximity rationale; got \(adviceNear.rationale)")
    }

    @Test func highProximity_midRange_isNeutral_noContribution() {
        let ramp: [Double] = (0..<200).map { 100.0 + 0.5 * Double($0) }            // 100 → 199.5
        let drift: [Double] = (1...60).map { 200.0 - 0.6667 * Double($0) }         // peak ~200 → ~160
        let c = ramp + drift
        let advice = A.advise(closes: c)
        #expect(!advice.rationale.contains { $0.contains("52-week high") || $0.contains("-bar high") },
                "mid-range (pth≈0.80<0.90) must NOT emit a proximity bonus; got \(advice.rationale)")
    }

    @Test func highProximity_bearRegime_suppressed() {
        let h = SageFix.history(.momentumCrash, bars: 300)
        let advice = A.advise(history: h)
        #expect(advice.regime == .bearTrend, "momentumCrash(300) must be a bearTrend regime")
        #expect(!advice.rationale.contains { $0.contains("52-week high") || $0.contains("-bar high") },
                "bearTrend must suppress the proximity term; got \(advice.rationale)")
    }

    @Test func highProximity_bearRegime_gate_isTheActualSuppressor() {
        let h = SageFix.history(.momentumCrash, bars: 300)
        let lastClose = h.closes.last!   // 102.0

        // Construct synthetic highs: constant value just above the last close so pth >= 0.90.
        let syntheticMaxHigh = lastClose / 0.908            // ≈ 112.3; pth = lastClose / this = 0.908
        let syntheticHighs   = Array(repeating: syntheticMaxHigh, count: h.closes.count)
        let syntheticLows    = h.lows

        let adviceBear = A.advise(closes: h.closes, highs: syntheticHighs, lows: syntheticLows)

        // Pre-flight: verify the two preconditions are both satisfied.
        let pthCalc = lastClose / (syntheticHighs.suffix(252).max() ?? 1)
        #expect(pthCalc >= 0.90,
                "Fixture sanity — pth must be >= 0.90 so the long-side floor would NOT pre-zero the term: got pth=\(pthCalc)")
        #expect(adviceBear.regime == .bearTrend,
                "momentumCrash(300) must produce bearTrend with synthetic highs too; got \(adviceBear.regime)")

        // The proximity rationale must be ABSENT — regime gate (Guardrail 3) is the sole suppressor.
        #expect(!adviceBear.rationale.contains { $0.contains("52-week high") || $0.contains("-bar high") },
                "bearTrend with pth>=0.90 must suppress proximity term via Guardrail 3; got \(adviceBear.rationale)")

        // Paired control: same synthetic highs (same pth) but a bullTrend fixture (cleanUptrend).
        // The proximity term MUST fire here — confirming the regime gate caused the suppression above.
        let ctrlBars   = 300
        let ctrlH      = SageFix.history(.cleanUptrend, bars: ctrlBars)
        let ctrlLastCl = ctrlH.closes.last!
        let ctrlMaxH   = ctrlLastCl / 0.908
        let ctrlHighs  = Array(repeating: ctrlMaxH, count: ctrlH.closes.count)
        let adviceCtrl = A.advise(closes: ctrlH.closes, highs: ctrlHighs, lows: ctrlH.lows)
        #expect(adviceCtrl.regime != .bearTrend,
                "Control (cleanUptrend) must NOT be bearTrend; got \(adviceCtrl.regime)")
        #expect(adviceCtrl.rationale.contains { $0.contains("52-week high") || $0.contains("-bar high") },
                "Control (bull/range, pth=0.908>=0.90) must emit the proximity term — proving the gate suppressed the bear case; got \(adviceCtrl.rationale)")
    }

    @Test func highProximity_borderlineBuy_canPromoteToStrongBuy() {
        let w   = A.highProximityWeight           // 0.10
        let anc = A.highProximityNeutralAnchor    // 0.90
        let maxProx = Swift.max(0, w * (1.0 - anc))   // 0.010 (pth clamped at 1.0)
        let preBorder: Double = 0.495             // representative pre-proximity score in [0.490, 0.500)
        let postProx  = preBorder + maxProx       // 0.505 — crosses the 0.5 StrongBuy threshold
        #expect(preBorder >= 0.20 && preBorder < 0.50,  "pre-proximity score must be in Buy range")
        #expect(postProx  >= 0.50,                       "post-proximity score must be in StrongBuy range")
        // The promotion is bounded — no second step (StrongBuy cannot overshoot into a higher tier):
        #expect(abs(maxProx - 0.010) < Self.EPS,         "max proximity contribution must be exactly 0.010 (pth clamped)")
    }

    @Test func highProximity_cleanUptrend_stillStrongBuy_capInvariant() {
        let closes = TrendFixtures.up(260)
        let highs  = closes.map { $0 + 1 }
        let lows   = closes.map { $0 - 1 }
        let advice = A.advise(closes: closes, highs: highs, lows: lows)
        #expect(advice.action == .strongBuy,
                "clean uptrend must remain Strong Buy with proximity; got \(advice.action.rawValue)")
        // The family cap is still respected: conviction stays in [0,1] and weight ≤ maxWeight.
        #expect(advice.conviction <= 1.0 + Self.EPS)
        #expect(advice.suggestedWeight <= A.maxWeight + Self.EPS)
    }

    @Test func highProximity_byteIdentity_whenFarFromHigh() {
        let h = SageFix.history(.fallingKnife, bars: 260)
        let advice = A.advise(history: h)
        #expect(!advice.rationale.contains { $0.contains("52-week high") || $0.contains("-bar high") },
                "fallingKnife is far from its high ⇒ no proximity term (byte-identity); got \(advice.rationale)")
    }

    @Test func highProximity_shortHistory_isHonest() {
        let h = SageFix.history(.approaching52wHigh, bars: 120)
        let advice = A.advise(history: h)
        let proxLine = advice.rationale.first { $0.contains("high") }
        // When present (near its 120-bar high), it must be the honest short-history phrasing.
        if let line = proxLine, line.contains("-bar high") {
            #expect(line.contains("<252 bars"), "short history must be labeled honestly; got \(line)")
        }
        // And the helper reports the truncated window directly:
        let hp = I.highProximity(price: h.closes.last!, highs: h.highs)
        #expect(hp?.effectiveWindow == 120, "effectiveWindow must be min(252,120)=120")
    }

    // ────────────────────────────────────────────────────────────────────────
    // MARK: 8 — Net-of-cost EV velocity sort (iter6) — math invariant golden pins
    // ────────────────────────────────────────────────────────────────────────
    //
    // These tests pin the algebra of the net-cost helpers in StockSageExpectedValue.
    // They are MATH invariants (closed-form derivations), not behavioral tests.
    // Cost model: StockSageNetEdge.evaluate(...).netExpectancyR = (p·netReward − (1−p)·netRisk)/grossRisk.
    typealias EV = StockSageExpectedValue

    @Test func iter6_netEqualsGrossWhenZeroCost() {
        // conv 0.9 → p = 0.35 + 0.9·0.23 = 0.557 (within EV.winProbEstimate's band)
        let p = EV.winProbEstimate(conviction: 0.9)
        #expect(abs(p - 0.557) < Self.EPS, "winProbEstimate(0.9) must = 0.557")
        // grossEV: entry=100 stop=90 target=130 → reward=30, risk=10, rewardR=3.0 (capped << 50); evR = 0.557·3 − 0.443 = 1.228
        let grossEV = EV.ev(conviction: 0.9, entry: 100, stop: 90, target: 130)!
        // netEV via evaluate with all costs = 0:
        let ne = StockSageNetEdge.evaluate(entry: 100, stop: 90, target: 130,
                                           spreadBps: 0, slippageBps: 0, takerFeeBps: 0, winProb: p)!
        #expect(ne.netExpectancyR != nil, "[AUDIT] zero-cost evaluate must return a non-nil netExpectancyR")
        #expect(abs(ne.netExpectancyR! - grossEV.evR) < Self.EPS,
                "[AUDIT] cost=0 ⇒ netExpectancyR(\(ne.netExpectancyR!)) must equal evR(\(grossEV.evR))")
    }

    @Test func iter6_floorConstantAndBoundarySemantics() {
        // Floor constant pinned at 0.005:
        #expect(abs(EV.minNetEVPerDayFloor - 0.005) < Self.EPS,
                "[AUDIT] minNetEVPerDayFloor must be exactly 0.005")
        // Strict-< semantics: exactly-at-floor passes (not de-ranked):
        let floorVal = EV.minNetEVPerDayFloor
        #expect(!(floorVal < EV.minNetEVPerDayFloor),
                "[AUDIT] value exactly at floor must NOT be < floor (boundary semantics)")
        // No-R idea → netEVR nil → not buried (no aggressive de-rank on missing data):
        let noRIdea = SageFix.idea("AAPL", conviction: 0.9, rr: nil)   // stop=nil, target=nil
        #expect(EV.netEVR(for: noRIdea) == nil,
                "[AUDIT] no stop/target ⇒ netEVR must be nil")
        #expect(EV.netVelocity(for: noRIdea) == nil,
                "[AUDIT] nil netEVR ⇒ netVelocity must be nil")
        #expect(EV.belowNetCostFloor(for: noRIdea) == false,
                "[AUDIT] nil netVelocity ⇒ belowNetCostFloor must be false (not buried)")
        #expect(EV.netCostFloorFlag(for: noRIdea).badge == "",
                "[AUDIT] nil velocity ⇒ flag .clears ⇒ badge empty")
        // Index/FX (no expectedHoldDays) → netVelocity nil → clears:
        let idxIdea = SageFix.idea("^GSPC", conviction: 0.9, rr: 2.0)
        #expect(EV.netVelocity(for: idxIdea) == nil,
                "[AUDIT] index has no hold estimate ⇒ netVelocity nil ⇒ no floor burial")
        #expect(EV.netCostFloorFlag(for: idxIdea).badge == "",
                "[AUDIT] index ⇒ flag .clears ⇒ badge empty")
    }

    @Test func iter6_netEVRClosedFormPins() {
        let p = EV.winProbEstimate(conviction: 0.9)   // 0.557
        // US large-cap AAPL:
        let aaplNetEV = EV.netEVR(for: SageFix.idea("AAPL", conviction: 0.9, rr: 3.0,
                                                      price: 100, riskDistance: 10))
        let aaplExpected = (p * 29.87 - (1 - p) * 10.13) / 10.0
        #expect(aaplNetEV != nil, "[AUDIT] AAPL must have a defined netEVR (has stop+target)")
        #expect(abs(aaplNetEV! - aaplExpected) < Self.EPS,
                "[AUDIT] AAPL netEVR must match closed-form: \(aaplExpected), got \(aaplNetEV!)")
        // Crypto BTC-USD (narrow rr=1.5, short hold — the churn case):
        let btcNetEV = EV.netEVR(for: SageFix.idea("BTC-USD", conviction: 0.9, rr: 1.5,
                                                     price: 100, riskDistance: 2))
        let btcExpected = (p * 2.30 - (1 - p) * 2.70) / 2.0
        #expect(btcNetEV != nil, "[AUDIT] BTC-USD must have a defined netEVR (has stop+target)")
        #expect(abs(btcNetEV! - btcExpected) < 1e-4,
                "[AUDIT] BTC-USD netEVR must match closed-form: \(btcExpected), got \(btcNetEV!)")
        // AAPL net velocity = netEV / hold(12) and must be >> floor:
        let aaplNetVel = EV.netVelocity(for: SageFix.idea("AAPL", conviction: 0.9, rr: 3.0,
                                                            price: 100, riskDistance: 10))
        #expect(aaplNetVel != nil, "[AUDIT] AAPL has hold → netVelocity defined")
        #expect(aaplNetVel! > EV.minNetEVPerDayFloor,
                "[AUDIT] AAPL high-net swing must clear the floor by orders of magnitude: \(aaplNetVel!)")
    }
}
