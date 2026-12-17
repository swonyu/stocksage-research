import Foundation

// MARK: - Cost-aware R:R (net edge after frictions)
//
// Gross reward:risk flatters every trade — it ignores the spread you cross twice, slippage,
// and commission. On a wide 4:1 setup the costs barely register; on a thin, high-turnover
// flip they can eat the entire edge. This nets them out: round-trip cost shrinks the reward
// AND widens the risk, so the NET R:R is what you actually trade. Pure + deterministic.
// Eligible fresh SIP spreads can raise the spread estimate; floors, slippage and fees
// remain assumptions. Even a measured spread is not a guaranteed execution price.

struct NetEdge: Sendable, Equatable {
    let grossRR: Double
    let netRR: Double               // after round-trip costs (can be ≤0 if costs exceed the target)
    let costPerShare: Double
    let costAsPctOfReward: Double    // round-trip cost ÷ gross reward (0–1+)
    let netExpectancyR: Double?      // per 1R of gross risk, if a win probability was supplied
    /// The win rate you must BEAT to be positive-EV AFTER costs: p* = 1/(1+netRR). It turns
    /// the cost model into a single falsifiable bar — if your honest hit rate is below this,
    /// the setup loses money no matter how good the gross R:R looks. nil when netRR ≤ 0 (no
    /// win rate profits — costs exceed the target).
    let breakEvenWinRate: Double?
    let verdict: String
    nonisolated var costErodesEdge: Bool { netRR < 1 || costAsPctOfReward > 0.33 }
    /// Does an estimated win probability clear the after-cost break-even bar? Strictly beats
    /// it; false when the setup is unprofitable at any win rate (breakEvenWinRate nil).
    nonisolated func clearsCost(estWinProb: Double) -> Bool {
        guard let p = breakEvenWinRate else { return false }
        return estWinProb > p
    }
}

enum StockSageNetEdge {
    /// A LABELED, asset-class default cost assumption — crypto and thin foreign listings
    /// carry far wider spreads than US large-caps or FX majors. Estimates, not quotes.
    struct CostAssumption: Sendable, Equatable {
        let spreadBps: Double
        let slippageBps: Double
        let assetClass: String
        /// Round-trip taker/exchange fee (both fills), bps of entry. Dominant on crypto; ~0 on
        /// commission-free equity brokers. Defaulted so existing constructions stay valid.
        let takerFeeBps: Double
        let perOrderMinimum: Double
        nonisolated var roundTripBps: Double { spreadBps + slippageBps + takerFeeBps }
        /// The PRICE-VISIBLE half of the round trip — spread + slippage, NO fees. A commission
        /// never moves a fill price, so anything comparing a measured planned-vs-fill price
        /// against the cost table must use THIS, not `roundTripBps` (see
        /// `StockSageJournal.measuredSlippage`). `roundTripBps` stays the gate/NetEdge number and
        /// is byte-identical: ~15 pins plus StockSagePaperTrader, StockSageBacktester and
        /// StockSageNetCostSim consume it.
        nonisolated var priceVisibleRoundTripBps: Double { spreadBps + slippageBps }
        nonisolated init(spreadBps: Double, slippageBps: Double, assetClass: String,
                         takerFeeBps: Double = 0, perOrderMinimum: Double = 0) {
            self.spreadBps = spreadBps; self.slippageBps = slippageBps
            self.assetClass = assetClass; self.takerFeeBps = takerFeeBps
            self.perOrderMinimum = perOrderMinimum
        }
    }

    private nonisolated static let emSuffixes: [String] = [".NS", ".BO", ".SS", ".SA", ".MX", ".AE", ".QA", ".CA", ".JO"]

    /// Pick a sensible round-trip cost estimate from the symbol's asset class (suffix).
    /// Crypto widest, FX majors tightest; foreign single-listings wider than US large-caps.
    nonisolated static func defaultCosts(forSymbol symbol: String) -> CostAssumption {
        let s = symbol.uppercased()
        if s.hasSuffix("-USD") { return CostAssumption(spreadBps: 30, slippageBps: 20, assetClass: "crypto", takerFeeBps: 20) } // 70bps incl. ~0.1%/fill taker
        if s.hasSuffix("=X")   { return CostAssumption(spreadBps: 4,  slippageBps: 3,  assetClass: "FX") }          // 7bps
        if s.hasPrefix("^")    { return CostAssumption(spreadBps: 5,  slippageBps: 3,  assetClass: "index") }       // 8bps
        if s.hasSuffix(".SR")  {
            return CostAssumption(spreadBps: 20, slippageBps: 10, assetClass: "intl (Tadawul)", takerFeeBps: 30, perOrderMinimum: 1.30)    
        }
        if emSuffixes.contains(where: s.hasSuffix) {
            return CostAssumption(spreadBps: 20, slippageBps: 10, assetClass: "intl (EM)", takerFeeBps: 30, perOrderMinimum: 1.30)   
        }
        if s.contains(".")     { return CostAssumption(spreadBps: 20, slippageBps: 10, assetClass: "intl", perOrderMinimum: 1.30) }         
        return CostAssumption(spreadBps: 8, slippageBps: 5, assetClass: "US large-cap")                             // 13bps
    }

    /// Current cost inputs. A verified fresh US book can only INCREASE the spread floor;
    /// two half-spread crossings equal this full spread. Other legs remain estimates.
    /// Symbol-only historical backtests deliberately keep using defaultCosts (no lookahead).
    nonisolated static func costs(forSymbol symbol: String, nbbo: StockSageNBBO?, now: Date = Date()) -> CostAssumption {
        let base = defaultCosts(forSymbol: symbol)
        guard StockSageMassive.covers(symbol), let nbbo, nbbo.matches(symbol),
              nbbo.costConditionVerified, let spread = nbbo.spreadBps(at: now) else { return base }
        return CostAssumption(spreadBps: max(base.spreadBps, spread), slippageBps: base.slippageBps,
                              assetClass: base.assetClass, takerFeeBps: base.takerFeeBps,
                              perOrderMinimum: base.perOrderMinimum)
    }

    /// Net reward:risk for a symbol using its current round-trip costs — ONE source of
    /// truth so the on-screen trade gate and the copied broker plan can't disagree on go/no-go. nil
    /// when the gross setup is degenerate (then callers fall back to gross). netRR is independent of
    /// winProb, so callers needing only the ratio can omit it. `annualFinancingRate`/`holdDays`
    /// default to 0 (byte-identical to before they existed) — a short-side caller should pass
    /// `StockSageExpectedValue.financingCostInputs(for:)`'s output so this convenience wrapper
    /// can't disagree with the ranking-driving `netEVR`/`netVelocity` figures for the same idea.
    nonisolated static func netRR(symbol: String, entry: Double, stop: Double, target: Double,
                                  annualFinancingRate: Double = 0, holdDays: Double = 0,
                                  winProb: Double? = nil, nbbo: StockSageNBBO? = nil,
                                  now: Date = Date()) -> Double? {
        let c = costs(forSymbol: symbol, nbbo: nbbo, now: now)
        return evaluate(entry: entry, stop: stop, target: target,
                        spreadBps: c.spreadBps, slippageBps: c.slippageBps,
                        takerFeeBps: c.takerFeeBps,
                        annualFinancingRate: annualFinancingRate, holdDays: holdDays,
                        winProb: winProb)?.netRR
    }

    nonisolated static func netRR(for idea: StockSageIdea, now: Date = Date()) -> Double? {
        evaluate(for: idea, now: now)?.netRR
    }

    /// One current cost result for an idea. Notional is in RAW quote units, just like
    /// PositionSize.notional; converting it to USD here would change the share count twice.
    /// No size means the existing bps-only estimate, not a fabricated broker minimum.
    nonisolated static func evaluate(for idea: StockSageIdea, winProb: Double? = nil,
                                     orderNotional: Double? = nil, now: Date = Date()) -> NetEdge? {
        guard let stop = idea.advice.stopPrice, let target = idea.advice.targetPrice else { return nil }
        let c = costs(forSymbol: idea.symbol, nbbo: idea.nbbo, now: now)
        let (rate, days) = StockSageExpectedValue.financingCostInputs(for: idea)
        return evaluate(entry: idea.price, stop: stop, target: target,
                        spreadBps: c.spreadBps, slippageBps: c.slippageBps, takerFeeBps: c.takerFeeBps,
                        annualFinancingRate: rate, holdDays: days, winProb: winProb,
                        perOrderMinimum: c.perOrderMinimum / StockSageCurrency.majorUnitValue(symbol: idea.symbol, rawValue: 1),
                        orderNotional: orderNotional)
    }

    nonisolated static let defaultShortBorrowRate = 0.03   // 3%/year

    /// Net reward:risk after round-trip frictions. Works for longs and shorts (uses absolute
    /// distances). `spreadBps`/`slippageBps` are round-trip, in bps of entry price;
    /// `commissionPerShare` is absolute. `annualFinancingRate`/`holdDays` (both default 0 — a
    /// same-day/cash-long position pays nothing, byte-identical to prior behavior) add the
    /// overnight borrow/margin leg — callers holding a SHORT position pass `defaultShortBorrowRate` and the
    /// idea's expected hold days so the net figure honestly reflects the cost of holding it.
    /// nil if the gross setup is degenerate.
    nonisolated static func evaluate(entry: Double, stop: Double, target: Double,
                                     spreadBps: Double = 0, slippageBps: Double = 0,
                                     commissionPerShare: Double = 0, takerFeeBps: Double = 0,
                                     annualFinancingRate: Double = 0, holdDays: Double = 0,
                                     winProb: Double? = nil,
                                     perOrderMinimum: Double = 0, orderNotional: Double? = nil) -> NetEdge? {
        let grossReward = abs(target - entry)
        let grossRisk = abs(entry - stop)
        guard grossReward > 0, grossRisk > 0, entry > 0 else { return nil }

        // Financing leg: rate·calendarDays/365 (calendar-day basis by design; see the map entry).
        let financingCost = entry * Swift.max(0, annualFinancingRate) * Swift.max(0, holdDays) / 365
        let effectiveCommission: Double = {
            let base = Swift.max(0, commissionPerShare)
            guard perOrderMinimum > 0, let notional = orderNotional, notional > 0 else { return base }
            let shares = notional / entry
            guard shares.isFinite, shares > 0 else { return base }
            return Swift.max(base, 2 * perOrderMinimum / shares)
        }()
        let cost = Swift.max(0, spreadBps + slippageBps + takerFeeBps) / 10_000 * entry
            + effectiveCommission + financingCost
        let grossRR = grossReward / grossRisk
        // Net figures (netRR/netExpectancyR/breakEvenWinRate) are derived from the SAME 50:1
        // ceiling StockSageExpectedValue.ev() already applies to rewardR — a hair-thin stop
        // (risk → 0) otherwise makes grossRR unbounded, which blows netRR/netExpectancyR up ~20x
        // past the properly-capped gross figure and collapses breakEvenWinRate toward 0, making
        // the net-cost gate (clearsCost) toothless for exactly the degenerate setups it exists to
        // catch. `grossRR` itself stays the true UNCAPPED ratio (still useful for display).
        let cappedGrossReward = Swift.min(grossRR, 50) * grossRisk
        let netReward = cappedGrossReward - cost
        let netRisk = grossRisk + cost
        let netRR = netReward / netRisk
        let costPct = cost / grossReward

        let netExpR: Double? = winProb.map { p in
            let pp = Swift.min(1, Swift.max(0, p))
            return (pp * netReward - (1 - pp) * netRisk) / grossRisk
        }

        let verdict: String
        if netRR <= 0 { verdict = "Costs exceed the target — don't take this." }
        else if netRR < 1 { verdict = "After costs R:R < 1 — skip." }
        else if costPct > 0.33 { verdict = "Costs eat \(Int((costPct * 100).rounded()))% of the target — thin." }
        else { verdict = "Costs take \(Int((costPct * 100).rounded()))% of the target — acceptable." }

        // The win rate that just breaks even after costs (nil if no win rate can profit).
        let breakEven: Double? = netRR > 0 ? 1 / (1 + netRR) : nil

        return NetEdge(grossRR: grossRR, netRR: netRR, costPerShare: cost,
                       costAsPctOfReward: costPct, netExpectancyR: netExpR,
                       breakEvenWinRate: breakEven, verdict: verdict)
    }
}

extension StockSageNetEdge {
    enum CryptoLiquidityTier: String, Sendable, CaseIterable {
        case majorBTCETH, large, mid, thin
    }

    struct CryptoCostEstimate: Sendable, Equatable {
        let tier: CryptoLiquidityTier
        let halfSpreadBps: Double        // one crossing; paid twice per round trip
        let slippageBps: Double          // round-trip
        let takerFeeBpsPerSide: Double   // per fill; paid twice per round trip
        let estimateLowBps: Double       // band edges — surfaced so no UI can show a false point
        let estimateHighBps: Double
        let assetClass: String           // always "crypto"
        let isEstimate: Bool             // always true
        nonisolated var roundTripBps: Double { 2 * halfSpreadBps + slippageBps + 2 * takerFeeBpsPerSide }
        nonisolated var disclaimer: String { "ESTIMATE only — your venue/tier/size differ; not a quote and not a promise." }
        /// Bridge into the existing `evaluate()` seam. CostAssumption's spread/slippage/taker are
        /// ROUND-TRIP by convention (see `defaultCosts`' 70bps comment), so: spread = 2·half,
        /// taker = 2·perSide.
        nonisolated var asCostAssumption: CostAssumption {
            CostAssumption(spreadBps: 2 * halfSpreadBps, slippageBps: slippageBps,
                           assetClass: assetClass, takerFeeBps: 2 * takerFeeBpsPerSide)
        }
    }

    /// Liquidity tier from the symbol + (optional) average daily dollar volume. Honesty floor:
    /// an UNKNOWN alt (advDollar nil) is `.mid`, never assumed deep. Reuses the liquidity
    /// engine's existing floors (thinBelow 2M / deepAbove 50M) — no new magic numbers.
    nonisolated static func cryptoTier(forSymbol symbol: String, advDollar: Double?) -> CryptoLiquidityTier {
        let s = symbol.uppercased()
        if s == "BTC-USD" || s == "ETH-USD" { return .majorBTCETH }
        guard let adv = advDollar else { return .mid }
        if adv < StockSageLiquidity.thinBelow { return .thin }
        if adv >= StockSageLiquidity.deepAbove { return .large }
        return .mid
    }

    nonisolated static func cryptoCosts(forSymbol symbol: String, advDollar: Double?) -> CryptoCostEstimate {
        switch cryptoTier(forSymbol: symbol, advDollar: advDollar) {
        case .majorBTCETH:
            return CryptoCostEstimate(tier: .majorBTCETH, halfSpreadBps: 2, slippageBps: 5.5,
                                      takerFeeBpsPerSide: 14, estimateLowBps: 21, estimateHighBps: 54,
                                      assetClass: "crypto", isEstimate: true)
        case .large:
            return CryptoCostEstimate(tier: .large, halfSpreadBps: 5.5, slippageBps: 14,
                                      takerFeeBpsPerSide: 17.5, estimateLowBps: 34, estimateHighBps: 86,
                                      assetClass: "crypto", isEstimate: true)
        case .mid:
            return CryptoCostEstimate(tier: .mid, halfSpreadBps: 17.5, slippageBps: 40,
                                      takerFeeBpsPerSide: 25, estimateLowBps: 70, estimateHighBps: 180,
                                      assetClass: "crypto", isEstimate: true)
        case .thin:
            return CryptoCostEstimate(tier: .thin, halfSpreadBps: 55, slippageBps: 130,
                                      takerFeeBpsPerSide: 30, estimateLowBps: 160, estimateHighBps: 440,
                                      assetClass: "crypto", isEstimate: true)
        }
    }

    /// Label the SAME current cost selection as ranking/gates. A verified live spread
    /// identifies its measured leg separately from the retained floor and other estimates.
    /// Crypto retains its existing display-only band and separate optimism disclosure.
    nonisolated static func costsDisplayLabel(forSymbol symbol: String, advDollar: Double?,
                                             nbbo: StockSageNBBO? = nil, now: Date = Date()) -> String {
        let costs = costs(forSymbol: symbol, nbbo: nbbo, now: now)
        if StockSageMassive.covers(symbol), let nbbo, nbbo.matches(symbol),
           nbbo.costConditionVerified, let spread = nbbo.spreadBps(at: now) {
            return String(format: "~%.2fbps est. total; Massive SIP spread %.2fbps (%.2fbps floor); slippage/fees estimated",
                          costs.roundTripBps, spread, defaultCosts(forSymbol: symbol).spreadBps)
        }
        guard costs.assetClass == "crypto" else {
            return "~\(Int(costs.roundTripBps))bps est. \(costs.assetClass)"
        }
        let band = cryptoCosts(forSymbol: symbol, advDollar: advDollar)
        return "~\(Int(band.estimateLowBps))–\(Int(band.estimateHighBps))bps est. crypto"
    }

    nonisolated static func costsDisplayNote(forSymbol symbol: String, advDollar: Double?) -> String {
        let costs = defaultCosts(forSymbol: symbol)
        guard costs.assetClass == "crypto" else { return "" }
        let band = cryptoCosts(forSymbol: symbol, advDollar: advDollar)
        guard band.estimateLowBps > costs.roundTripBps else { return "" }
        return " — net below is priced at the ~\(Int(costs.roundTripBps))bps floor, so it is OPTIMISTIC vs this band; your real thin-alt cost is higher"
    }

    /// Standalone-sentence form of `costsDisplayNote` for the itemized ledger (a full caption row,
    /// not an inline suffix). nil (no row) unless the crypto band's low exceeds the flat priced cost.
    nonisolated static func costsOptimismSentence(forSymbol symbol: String, advDollar: Double?) -> String? {
        let costs = defaultCosts(forSymbol: symbol)
        guard costs.assetClass == "crypto" else { return nil }
        let band = cryptoCosts(forSymbol: symbol, advDollar: advDollar)
        guard band.estimateLowBps > costs.roundTripBps else { return nil }
        return "Net above is priced at the ~\(Int(costs.roundTripBps))bps crypto floor — OPTIMISTIC vs the ~\(Int(band.estimateLowBps))–\(Int(band.estimateHighBps))bps this thin alt really costs; your true net is lower."
    }
}
