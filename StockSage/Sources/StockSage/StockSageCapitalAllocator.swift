import Foundation

// MARK: - Capital allocator (half-Kelly, edge-weighted, heat-capped)
//
// Turns a board of ranked ideas into a concrete "how much in each" plan by COMPOSING three
// already-tested engines — StockSageExpectedValue (fundability + edge), StockSageKelly (the
// per-idea fraction), and StockSagePositionSizer (whole shares). No new financial math.
// Total open heat is HARD-CAPPED: the edge-weighted half-Kelly fractions are scaled down
// uniformly so Σ risk ≤ maxHeat, and the whole-share floor keeps REALIZED heat ≤ the cap.
// Pure + deterministic. Honest: half-Kelly off ESTIMATED edges (conviction is NOT a
// probability); the per-position risk is the loss at the stop — a correlated gap can lose more.

struct AllocatedPosition: Sendable, Equatable, Identifiable {
    let symbol: String
    let riskFraction: Double   // account fraction at risk after heat-scaling
    let shares: Int            // whole shares (floored — never over-risk)
    let dollarsAtRisk: Double  // shares × |entry − stop|
    let notional: Double       // shares × entry
    let halfKelly: Double      // raw half-Kelly fraction pre-scale (transparency)
    let evR: Double            // the expected value in R that earned the weight
    var id: String { symbol }
}

struct CapitalAllocation: Sendable, Equatable {
    let positions: [AllocatedPosition]   // desc by riskFraction, tie-break asc symbol
    let totalHeat: Double                // Σ USD-normalized dollarsAtRisk ÷ account — ≤ maxHeat
    let requestedHeat: Double            // Σ of the fundable weights AFTER the correlation haircut, BEFORE heat-scaling
    let scaleApplied: Double             // ≤1 when the cap bound; 1 otherwise
    let account: Double
    let maxHeat: Double
    let caveat: String
    let fundableCandidateCount: Int
    let unpricedSymbols: [String]         
    let truncatedForHeat: [String]
}

enum StockSageCapitalAllocator {
    nonisolated static let caveat = "Allocations are HALF-Kelly off ESTIMATED edges (conviction is not a probability); total open heat is hard-capped and whole shares floor each position, so realized heat stays ≤ the cap. Volatility is priced ONCE (the single most-binding brake), so a name that is both absolutely volatile and spiking versus its own history is sized larger than a compounded-brake model would allow. Each line sizes the loss at its stop — a correlated gap can lose more."

    enum AllocationStrategy: String { case uniformScale, greedyKnapsack }

    nonisolated static func allocate(ideas: [StockSageIdea], account: Double, maxHeat: Double = 0.08,
                                     calibration: StockSageConvictionCalibration? = nil,
                                     regime: MarketRegime? = nil,
                                     fxRatesToUSD: [String: Double] = [:],
                                     strategy: AllocationStrategy = .uniformScale) -> CapitalAllocation {
        let cap = Swift.min(Swift.max(0, maxHeat), 1)
        var unpriced: Set<String> = []
        func empty() -> CapitalAllocation {
            CapitalAllocation(positions: [], totalHeat: 0, requestedHeat: 0, scaleApplied: 1,
                              account: account, maxHeat: cap, caveat: caveat, fundableCandidateCount: 0,
                              unpricedSymbols: unpriced.sorted(), truncatedForHeat: [])
        }
        guard account > 0, account.isFinite, cap > 0, maxHeat.isFinite else { return empty() }

        struct Fundable { let idea: StockSageIdea; let symbol: String; let entry: Double; let stop: Double; let weight: Double; let halfKelly: Double; let evR: Double; let velocity: Double }
        var fundable: [Fundable] = []
        for idea in ideas {
            let a = idea.advice
            guard a.action == .buy || a.action == .strongBuy,
                  let stop = a.stopPrice, let target = a.targetPrice, idea.price > 0,
                  let ev = StockSageExpectedValue.ev(conviction: a.conviction, entry: idea.price, stop: stop, target: target, calibration: calibration),
                  ev.evR > 0 else { continue }
            // COST GATE: don't deploy real dollars into a setup that's net-negative after round-trip
            // frictions (spread+slippage+taker). The rank keys + best-bet already exclude these via
            // clearsCostAfterFrictions, but the allocator — which emits the ACTUAL shares — did not,
            // so a thin high-cost crypto flip the boards hid could still be funded. (Sizing still uses
            // gross Kelly here; net-payoff sizing is a separate change to keep the verified test math.)
            let costs = StockSageNetEdge.costs(forSymbol: idea.symbol, nbbo: idea.nbbo)
            guard let ne = StockSageNetEdge.evaluate(entry: idea.price, stop: stop, target: target,
                                                     spreadBps: costs.spreadBps, slippageBps: costs.slippageBps,
                                                     takerFeeBps: costs.takerFeeBps, winProb: ev.winProbEstimate),
                  ne.clearsCost(estWinProb: ev.winProbEstimate) else { continue }
            let k = StockSageKelly.compute(winRate: ev.winProbEstimate, payoffRatio: ev.rewardR, accountSize: account)
            // Weight off suggestedFraction (= half-Kelly HARD-CAPPED at Kelly's 20% per-position
            // limit), NOT raw half-Kelly — so a lone idea under maxHeat can't sit at up to 50% risk.
            guard k.suggestedFraction > 0 else { continue }
            var weight = regime.map { StockSageRegime.adjustedWeight(base: k.suggestedFraction, bias: $0.sizingBias, cap: StockSageKelly.maxFraction) } ?? k.suggestedFraction
            let scalerBrake = idea.realizedVol.map { 1 / StockSageExpectedValue.cryptoRiskScaler(annualizedVol: $0) } ?? 1
            let regimeBrake = idea.volRegime?.sizingMultiplier ?? 1
            weight *= Swift.min(scalerBrake, regimeBrake)
            guard weight > 0 else { continue }
            guard StockSagePositionSizer.rawQuoteUnitToUSD(symbol: idea.symbol, fxRatesToUSD: fxRatesToUSD) != nil else {
                unpriced.insert(idea.symbol)
                continue
            }
            fundable.append(Fundable(idea: idea, symbol: idea.symbol, entry: idea.price, stop: stop,
                                     weight: weight, halfKelly: k.halfKelly, evR: ev.evR,
                                     velocity: StockSageExpectedValue.velocity(for: idea, calibration: calibration) ?? 0))
        }
        guard !fundable.isEmpty else { return empty() }

        let sparkBy = Dictionary(ideas.map { ($0.symbol, $0.spark) }, uniquingKeysWith: { a, _ in a })
        let rawWeights = fundable.map(\.weight)
        let fundReturns = fundable.map { StockSagePortfolioAnalytics.dailyReturns(sparkBy[$0.symbol] ?? []) }
        let adjWeights = StockSageCorrelationCluster.correlationAdjustedWeights(
            symbols: fundable.map(\.symbol), weights: rawWeights, returns: fundReturns)
        let deweightedForCorrelation = zip(rawWeights, adjWeights).contains { $0 - $1 > 1e-12 }
        if deweightedForCorrelation {
            fundable = zip(fundable, adjWeights).map { f, w in
                Fundable(idea: f.idea, symbol: f.symbol, entry: f.entry, stop: f.stop, weight: w, halfKelly: f.halfKelly, evR: f.evR, velocity: f.velocity)
            }
        }

        let qualifiedCount = fundable.count
        var truncatedForHeat: [String] = []
        let requestedHeat = fundable.reduce(0) { $0 + $1.weight }
        var scaleApplied = requestedHeat > cap ? cap / requestedHeat : 1
        if strategy == .greedyKnapsack, requestedHeat > cap {
            var cum = 0.0
            var kept: [Fundable] = []
            let ordered = fundable.sorted(by: { $0.velocity > $1.velocity })
            for f in ordered {
                if cum + f.weight <= cap + 1e-12 {
                    kept.append(f); cum += f.weight
                } else if cap - cum > 1e-9 {
                    kept.append(Fundable(idea: f.idea, symbol: f.symbol, entry: f.entry, stop: f.stop,
                                         weight: cap - cum, halfKelly: f.halfKelly, evR: f.evR,
                                         velocity: f.velocity))
                    cum = cap
                    break
                } else { break }
            }
            fundable = kept
            // Never-sized names as the velocity-ordered SLICE after the last kept one — NOT a Set
            // difference, which would collapse the duplicate tickers this file deliberately keeps.
            truncatedForHeat = ordered.dropFirst(kept.count).map(\.symbol)
            scaleApplied = 1   // knapsack truncates instead of scaling
        }

        var positions: [AllocatedPosition] = []
        var rejectedForCosts: [String] = []
        var usdAtRisk = 0.0
        for f in fundable {
            let scaled = f.weight * scaleApplied
            guard let ps = StockSagePositionSizer.size(account: account, riskFraction: scaled,
                                                       entry: f.entry, stop: f.stop,
                                                       symbol: f.symbol, fxRatesToUSD: fxRatesToUSD),
                  ps.shares > 0,
                  let rawUnit = StockSagePositionSizer.rawQuoteUnitToUSD(symbol: f.symbol, fxRatesToUSD: fxRatesToUSD) else { continue }
            let p = StockSageExpectedValue.winProbEstimate(conviction: f.idea.advice.conviction, calibration: calibration)
            guard let edge = StockSageNetEdge.evaluate(for: f.idea, winProb: p, orderNotional: ps.notional),
                  edge.clearsCost(estWinProb: p) else {
                rejectedForCosts.append(f.symbol)
                continue
            }
            // ponytail: leave rejected risk in cash; redistributing it requires a new sizing/cost pass.
            usdAtRisk += ps.dollarsAtRisk * rawUnit
            positions.append(AllocatedPosition(symbol: f.symbol, riskFraction: scaled, shares: ps.shares,
                                               dollarsAtRisk: ps.dollarsAtRisk, notional: ps.notional,
                                               halfKelly: f.halfKelly, evR: f.evR))
        }

        let totalHeat = usdAtRisk / account
        let sorted = positions.sorted(by: positionOrder)
        var finalCaveat = caveat
        if !rejectedForCosts.isEmpty {
            finalCaveat += " Excluded after final-size cost check: " + rejectedForCosts.sorted().joined(separator: ", ") + ". Released risk stays in cash."
        }
        if !truncatedForHeat.isEmpty {
            // Sorted for a stable rendering: `truncatedForHeat` is velocity-ordered and
            // `sorted(by:)` is not stable, so on velocity ties the slice order is unspecified.
            finalCaveat += " Heat cap reached: \(truncatedForHeat.count) qualified idea(s) were NOT funded — " + truncatedForHeat.sorted().joined(separator: ", ") + ". This plan is the fastest-velocity slice that fits the \(String(format: "%.0f%%", cap * 100)) cap, not the whole board."
        }
        if deweightedForCorrelation { finalCaveat += " A correlated cluster was de-weighted to count as ~one bet, not several." }
        if let regime, abs(regime.sizingBias - 1) > 0.01 {
            finalCaveat += String(format: " Sized ×%.2f for the %@ regime.", regime.sizingBias, regime.state.rawValue)
        }
        return CapitalAllocation(positions: sorted, totalHeat: totalHeat, requestedHeat: requestedHeat,
                                 scaleApplied: scaleApplied, account: account, maxHeat: cap, caveat: finalCaveat,
                                 fundableCandidateCount: qualifiedCount - rejectedForCosts.count,
                                 unpricedSymbols: unpriced.sorted(), truncatedForHeat: truncatedForHeat)
    }

    /// #8 (BUGHUNT_NEWENGINES): the position sort is a TOTAL order, not just (risk desc, symbol
    /// asc). `Array.sorted(by:)` is not guaranteed stable, so two rows tying on BOTH keys
    /// (duplicate symbols at equal half-Kelly — the allocator does not dedup symbols) previously
    /// had unspecified relative order, defeating this file's "Pure + deterministic" contract.
    /// Chain: riskFraction desc → symbol asc (raw `<`: "BTC" < "btc", case pairs never tie —
    /// deliberate, keeps every pre-existing distinct-symbol order byte-identical) →
    /// dollarsAtRisk desc → notional desc. Exposed (not private) so the test can pin the chain.
    nonisolated static func positionOrder(_ a: AllocatedPosition, _ b: AllocatedPosition) -> Bool {
        if a.riskFraction != b.riskFraction { return a.riskFraction > b.riskFraction }
        if a.symbol != b.symbol { return a.symbol < b.symbol }
        if a.dollarsAtRisk != b.dollarsAtRisk { return a.dollarsAtRisk > b.dollarsAtRisk }
        return a.notional > b.notional
    }

    /// Marginal sizing for ONE new idea against the LIVE book — "I have an idea + an open
    /// book, how much do I add?" Heat-headroom capped (never pushes total open risk past
    /// `maxHeat`) and correlation-gated (refuses a name that's really doubling down on a
    /// held one). Composes the same half-Kelly + heat + cluster-check engines as `allocate`,
    /// just for a single candidate against an already-open book instead of a fresh deploy.
    nonisolated static func suggestAdd(
        idea: StockSageIdea,
        openTrades: [(shares: Double, entry: Double, stop: Double)],
        holdings: [(symbol: String, returns: [Double])],
        candidateReturns: [Double],
        account: Double,
        maxHeat: Double = 0.10,
        correlationThreshold: Double = 0.80,
        calibration: StockSageConvictionCalibration? = nil,
        fxRatesToUSD: [String: Double] = [:]
    ) -> AddSuggestion? {
        // Existing openTrades inputs are already USD-normalized (they carry no symbols).
        // Candidate prices and returned dollar fields remain raw-native, like allocate().
        guard account > 0, account.isFinite else { return nil }
        let a = idea.advice
        guard let stop = a.stopPrice, let target = a.targetPrice, idea.price > 0,
              let ev = StockSageExpectedValue.ev(conviction: a.conviction, entry: idea.price, stop: stop,
                                                 target: target, calibration: calibration) else { return nil }

        let cap = Swift.min(Swift.max(0, maxHeat), 1)
        let heat = StockSagePortfolioHeat.compute(openTrades: openTrades, accountSize: account)
        let heatBefore = heat?.heatPct ?? 0
        let headroom = Swift.max(0, cap - heatBefore)
        let cluster = StockSageClusterCheck.check(candidate: idea.symbol, candidateReturns: candidateReturns,
                                                   holdings: holdings, threshold: correlationThreshold)

        func blocked(_ reason: String) -> AddSuggestion {
            AddSuggestion(symbol: idea.symbol, approved: false, riskFraction: 0, shares: 0, dollarsAtRisk: 0,
                         heatBefore: heatBefore, heatHeadroom: headroom,
                         nearestCorrelation: cluster?.nearest?.correlation, reason: reason, caveat: caveat)
        }

        // Concentration gate FIRST — a correlated name is a bad add regardless of edge.
        if let cluster, cluster.isConcentrating { return blocked(cluster.note) }
        guard ev.evR > 0 else { return blocked("No positive edge for \(idea.symbol) at the current stop/target.") }
        guard StockSagePositionSizer.rawQuoteUnitToUSD(symbol: idea.symbol, fxRatesToUSD: fxRatesToUSD) != nil else {
            return blocked(StockSagePositionSizer.unavailableFXMessage)
        }

        let k = StockSageKelly.compute(winRate: ev.winProbEstimate, payoffRatio: ev.rewardR, accountSize: account)
        // Same per-position cap `allocate` uses (suggestedFraction, not raw halfKelly), further
        // capped by whatever heat headroom remains — never pushes total book risk past maxHeat.
        let suggested = Swift.min(k.suggestedFraction, headroom)
        guard suggested > 0,
              let ps = StockSagePositionSizer.size(account: account, riskFraction: suggested, entry: idea.price, stop: stop,
                                                  symbol: idea.symbol, fxRatesToUSD: fxRatesToUSD),
              ps.shares > 0 else {
            return blocked(headroom <= 0
                ? "No heat headroom left — the book is already at \(Int((heatBefore * 100).rounded()))% open risk."
                : "Position size rounds to zero shares at this account size.")
        }
        guard let edge = StockSageNetEdge.evaluate(for: idea, winProb: ev.winProbEstimate, orderNotional: ps.notional),
              edge.clearsCost(estWinProb: ev.winProbEstimate) else {
            return blocked("Estimated costs exceed the edge at the final share size, including per-order broker minimums.")
        }
        let reason = suggested < k.suggestedFraction
            ? "Capped by remaining heat headroom (\(Int((headroom * 100).rounded()))% left of the \(Int((cap * 100).rounded()))% cap)."
            : "Half-Kelly sized off the estimated edge (evR \(String(format: "%.2f", ev.evR)))."
        return AddSuggestion(symbol: idea.symbol, approved: true, riskFraction: suggested, shares: ps.shares,
                             dollarsAtRisk: ps.dollarsAtRisk, heatBefore: heatBefore, heatHeadroom: headroom,
                             nearestCorrelation: cluster?.nearest?.correlation, reason: reason, caveat: caveat)
    }

    nonisolated static func rebalanceToEdge(
        holdings: [(symbol: String, value: Double)],
        ideas: [StockSageIdea],
        band: Double = 0.03,
        maxHeat: Double = 0.10,
        correlationThreshold: Double = 0.80,
        calibration: StockSageConvictionCalibration? = nil
    ) -> EdgeRebalancePlan? {
        let heldSymbols = Set(holdings.filter { $0.value > 0 }.map { $0.symbol.uppercased() })
        let ideaBySymbol = Dictionary(ideas.map { ($0.symbol.uppercased(), $0) }, uniquingKeysWith: { a, _ in a })

        // Positive, buy-family edge only (mirrors `allocate`'s own gate) — a held name whose idea
        // has gone flat/negative, or has none at all, is simply never added to `targets`.
        func rawWeight(_ idea: StockSageIdea) -> Double? {
            let a = idea.advice
            guard a.action == .buy || a.action == .strongBuy, idea.price > 0,
                  let ev = StockSageExpectedValue.ev(for: idea, calibration: calibration), ev.evR > 0 else { return nil }
            return ev.evR
        }

        // Correlation baseline for gating NEW entrants: every currently-held symbol's own idea (if
        // any) supplies its return series — a held name doesn't need to be independently fundable to
        // serve as the "you already own this exposure" baseline. Sorted for deterministic output.
        let heldReturnSeries: [(symbol: String, returns: [Double])] = heldSymbols.sorted().compactMap { sym in
            guard let idea = ideaBySymbol[sym] else { return nil }
            let r = StockSagePortfolioAnalytics.dailyReturns(idea.spark)
            return r.count >= 2 ? (symbol: idea.symbol, returns: r) : nil
        }

        var heldWeights: [String: Double] = [:]
        var newWeights: [String: Double] = [:]
        var excludedSymbols: [String] = []
        var excludedNotes: [String] = []
        for idea in ideas {
            guard let w = rawWeight(idea) else { continue }
            if heldSymbols.contains(idea.symbol.uppercased()) {
                heldWeights[idea.symbol] = w
            } else {
                let candidateReturns = StockSagePortfolioAnalytics.dailyReturns(idea.spark)
                if let cluster = StockSageClusterCheck.check(candidate: idea.symbol, candidateReturns: candidateReturns,
                                                              holdings: heldReturnSeries, threshold: correlationThreshold),
                   cluster.isConcentrating {
                    excludedSymbols.append(idea.symbol)
                    excludedNotes.append(cluster.note)
                    continue
                }
                newWeights[idea.symbol] = w
            }
        }

        if newWeights.count >= 3 {
            let newSymbols = newWeights.keys.sorted()
            let newReturns = newSymbols.map { StockSagePortfolioAnalytics.dailyReturns(ideaBySymbol[$0.uppercased()]?.spark ?? []) }
            let adjusted = StockSageCorrelationCluster.correlationAdjustedWeights(
                symbols: newSymbols, weights: newSymbols.map { newWeights[$0]! }, returns: newReturns)
            for (symbol, weight) in zip(newSymbols, adjusted) { newWeights[symbol] = weight }
        }

        // Closed-form single-pass churn cap: solve for the scale factor on the NEW pool such that,
        // after `Rebalance.plan` renormalizes targets to sum 1, the new pool's combined share is
        // exactly `cap` — Σnew·scale / (Σheld + Σnew·scale) = cap ⟹ scale = cap/(1−cap) · Σheld/Σnew.
        let heldRaw = heldWeights.values.reduce(0, +)
        let newRaw = newWeights.values.reduce(0, +)
        let cap = Swift.min(Swift.max(0, maxHeat), 1)
        var cappedNew = false
        if heldRaw > 0, newRaw > 0, cap < 1, newRaw / (heldRaw + newRaw) > cap {
            let scale = (cap / (1 - cap)) * heldRaw / newRaw
            newWeights = newWeights.mapValues { $0 * scale }
            cappedNew = true
        }

        var targets = heldWeights
        for (symbol, weight) in newWeights { targets[symbol] = weight }

        var concentrationCapped = false
        var concentrationUnavoidable = false
        let targetsSum = targets.values.reduce(0, +)
        if targetsSum > 0 {
            var shares = targets.mapValues { $0 / targetsSum }
            let posCap = StockSageKelly.maxFraction
            var anyOverCap = false
            for _ in 0..<shares.count {
                let overCap = shares.filter { $0.value > posCap }
                guard !overCap.isEmpty else { break }
                anyOverCap = true
                var excess = 0.0
                for (symbol, share) in overCap { excess += share - posCap; shares[symbol] = posCap }
                let underCapKeys = shares.keys.filter { shares[$0]! < posCap }
                let underCapTotal = underCapKeys.reduce(0) { $0 + shares[$1]! }
                guard underCapTotal > 0 else { break }   // nothing left to redistribute into
                for symbol in underCapKeys { shares[symbol]! += excess * (shares[symbol]! / underCapTotal) }
            }
            if anyOverCap {
                let redistributedSum = shares.values.reduce(0, +)
                if abs(redistributedSum - 1.0) < 1e-9 {
                    targets = shares   // fully absorbed — Rebalance.plan's renormalization is a no-op here
                    concentrationCapped = true
                } else {
                    concentrationUnavoidable = true   // capping would be silently undone by renormalization — don't pretend
                }
            }
        }

        guard let plan = StockSageRebalance.plan(holdings: holdings, targets: targets, band: band) else { return nil }

        var note = "Targets are each name's positive, buy-family EV estimate (evR), normalized across the held book + new ideas — this chases EDGE, not equal risk. A held name with no current positive-EV idea is trimmed toward the exit. evR decays as price moves; these are reweight targets, not fills, and ignore spread/slippage/tax/min-lot."
        if cappedNew {
            note += String(format: " New-idea entries were capped at a combined %.0f%% of the reweighted book this pass to limit one-shot churn into unproven names.", cap * 100)
        }
        if concentrationCapped {
            note += String(format: " One or more targets were capped at %.0f%% of the book (the same per-position ceiling Kelly sizing uses elsewhere) and the excess redistributed.", StockSageKelly.maxFraction * 100)
        }
        if concentrationUnavoidable {
            note += String(format: " ⚠ CONCENTRATION WARNING: this book has too few fundable names to keep any single position under the usual %.0f%% ceiling — at least one target here exceeds it. Size cautiously; do not treat this as a diversified plan.", StockSageKelly.maxFraction * 100)
        }
        if !excludedNotes.isEmpty {
            note += " Excluded (correlation-blocked): " + excludedNotes.joined(separator: " ")
        }
        return EdgeRebalancePlan(plan: plan, excludedSymbols: excludedSymbols.sorted(), note: note)
    }
}

struct AddSuggestion: Sendable, Equatable {
    let symbol: String
    let approved: Bool
    let riskFraction: Double      // suggested heat to add (0 if blocked)
    let shares: Int
    let dollarsAtRisk: Double
    let heatBefore: Double        // current portfolio heat (fraction, 0–1)
    let heatHeadroom: Double      // maxHeat - heatBefore, floored at 0
    let nearestCorrelation: Double?
    let reason: String            // why this size / why blocked
    let caveat: String
}

/// Result of `StockSageCapitalAllocator.rebalanceToEdge` — the underlying `RebalancePlan` (reused
/// verbatim, same `trades`/`isBalanced`) plus the transparency the edge-weighting adds: which
/// brand-new ideas were excluded for concentration, and why.
struct EdgeRebalancePlan: Sendable, Equatable {
    let plan: RebalancePlan
    let excludedSymbols: [String]   // new ideas excluded for correlation-blocking (asc by symbol)
    let note: String
}
