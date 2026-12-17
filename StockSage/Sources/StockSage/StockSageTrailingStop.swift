import Foundation


struct TrailingStop: Sendable, Equatable {
    let level: Double         // suggested stop price (for a long): highestHigh − k·ATR
    let atr: Double           // current ATR
    let multiple: Double      // k (ATRs of room)
    let distancePct: Double   // how far below the last close, %
}

enum StockSageTrailingStop {
    /// Chandelier exit for a LONG: highestHigh(period) − k·ATR. nil if ATR can't be
    /// computed, the level is non-positive, or it isn't below the last close (a stop
    /// at/above price means it would already be hit — not a usable trailing level).
    nonisolated static func suggest(highs: [Double], lows: [Double], closes: [Double],
                                    multiple: Double = 3, period: Int = 14) -> TrailingStop? {
        guard multiple > 0, let last = closes.last, last > 0,
              let anchorHigh = highs.suffix(period).max(),
              let atr = StockSageIndicators.atr(highs: highs, lows: lows, closes: closes, period: period),
              atr > 0 else { return nil }
        let level = anchorHigh - multiple * atr
        guard level > 0, level < last else { return nil }
        return TrailingStop(level: level, atr: atr, multiple: multiple,
                            distancePct: (last - level) / last * 100)
    }

    nonisolated static func recompute(highs: [Double], lows: [Double], closes: [Double],
                                      entryIndex: Int, multiple: Double = 3, period: Int = 14) -> TrailingStop? {
        let n = closes.count
        guard highs.count == n, lows.count == n, multiple > 0,
              entryIndex >= 0, entryIndex < n - 1,            // need ≥1 bar after entry
              let last = closes.last, last > 0 else { return nil }
        var anchorHigh = highs[entryIndex]                    // highest high since entry (monotonic ↑)
        var ratchet = -Double.greatestFiniteMagnitude
        var lastATR = 0.0
        for b in (entryIndex + 1)..<n {
            anchorHigh = Swift.max(anchorHigh, highs[b])
            // ATR needs > period bars of history; if entryIndex is early in the supplied window it may
            // not be computable yet at THIS bar — skip it (don't abort the whole computation) and pick
            // the ratchet up once enough bars have accumulated. Only the FINAL level needs to be usable.
            guard let atr = StockSageIndicators.atr(highs: Array(highs[0...b]), lows: Array(lows[0...b]),
                                                    closes: Array(closes[0...b]), period: period),
                  atr > 0 else { continue }
            ratchet = Swift.max(ratchet, anchorHigh - multiple * atr)   // up-only, same as the backtester
            lastATR = atr
        }
        guard lastATR > 0, ratchet > 0, ratchet < last else { return nil }
        return TrailingStop(level: ratchet, atr: lastATR, multiple: multiple,
                            distancePct: (last - ratchet) / last * 100)
    }
}
