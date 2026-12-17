import Foundation

enum StockSageHoldingOverlap {

    /// Correlation at or above which two names are treated as substantially the same exposure.
    /// Matches StockSageCorrelationCluster's own threshold so the two cannot disagree about what
    /// "correlated" means.
    nonisolated static let threshold = StockSageCorrelationCluster.threshold
    /// Minimum overlapping observations before a correlation is trustworthy at all.
    nonisolated static let minObservations = 20

    struct Overlap: Sendable, Equatable {
        let heldSymbol: String
        let correlation: Double
        /// True when the two sit in different markets — the case most likely to feel like
        /// diversification while being none.
        let crossMarket: Bool
    }

    nonisolated static func overlapsDated(candidate: String,
                                          candidateReturns: [(date: Date, ret: Double)],
                                          held: [(symbol: String, returns: [(date: Date, ret: Double)])],
                                          threshold: Double = threshold)
        -> (overlaps: [Overlap], skipped: Int)? {
        let others = held.filter { $0.symbol.uppercased() != candidate.uppercased() }
        guard !others.isEmpty, candidateReturns.count >= minObservations else { return nil }
        var out: [Overlap] = []
        var skipped = 0
        for h in others {
            let aligned = StockSagePortfolioAnalytics.alignByDate([candidateReturns, h.returns])
            guard aligned.count == 2, aligned[0].count >= minObservations,
                  let r = StockSagePortfolioAnalytics.correlation(aligned[0], aligned[1]) else {
                skipped += 1
                continue
            }
            guard r >= threshold else { continue }   // scored and cleared — a real answer, not a gap
            out.append(Overlap(heldSymbol: h.symbol.uppercased(), correlation: r,
                               crossMarket: isCrossMarket(candidate, h.symbol)))
        }
        guard skipped < others.count else { return nil }   // nothing scorable ⇒ no claim either way
        return (out.sorted { $0.correlation > $1.correlation }, skipped)
    }

    /// Tadawul names carry a .SR suffix; anything else in this universe is US-listed.
    nonisolated static func isCrossMarket(_ a: String, _ b: String) -> Bool {
        let aSaudi = a.uppercased().hasSuffix(".SR")
        let bSaudi = b.uppercased().hasSuffix(".SR")
        return aSaudi != bSaudi
    }

    /// One honest sentence for the UI, or nil when there is nothing to say.
    ///
    /// `skipped` is holdings that could not be scored. This warning is BAD news, so an unchecked
    /// holding can only mean there may be more of it — the sentence says so rather than letting
    /// "you already hold X" read as the complete list.
    nonisolated static func warning(for overlaps: [Overlap], skipped: Int = 0) -> String? {
        guard let top = overlaps.first else { return nil }
        let pct = Int((top.correlation * 100).rounded())
        let others = overlaps.count - 1
        let alsoText = others > 0 ? " (and \(others) other held name\(others == 1 ? "" : "s"))" : ""
        let crossText = top.crossMarket
            ? " Different markets, but the same bet — splitting it across exchanges does not diversify it."
            : ""
        let skippedText = skipped > 0
            ? " \(skipped) other holding\(skipped == 1 ? "" : "s") could not be checked (too few shared trading days)."
            : ""
        return "You already hold \(top.heldSymbol), which has moved \(pct)% with this name\(alsoText)."
            + crossText
            + " Sizing both as independent positions understates your real concentration."
            + skippedText
    }
}
