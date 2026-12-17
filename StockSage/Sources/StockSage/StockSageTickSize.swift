import Foundation


enum StockSageTickSize {

    nonisolated static func tadawulTick(forPrice p: Double) -> Double {
        switch p {
        case ..<25:    return 0.01
        case ..<50:    return 0.02
        case ..<100:   return 0.05
        case ..<250:   return 0.10
        case ..<500:   return 0.20
        default:       return 0.50
        }
    }

    /// Nearest tick-grid price for a Tadawul order at this level.
    nonisolated static func tadawulRounded(_ p: Double) -> Double {
        let tick = tadawulTick(forPrice: p)
        return (p / tick).rounded() * tick
    }

    /// True when the price already sits on the tick grid (within float noise).
    nonisolated static func tadawulAligned(_ p: Double) -> Bool {
        abs(p - tadawulRounded(p)) < 1e-9
    }

    nonisolated static func placeabilityNote(symbol: String, entry: Double?, stop: Double?,
                                             target: Double?) -> String? {
        guard symbol.uppercased().hasSuffix(".SR") else { return nil }
        var parts: [String] = []
        for (label, value) in [("entry", entry), ("stop", stop), ("target", target)] {
            guard let v = value, v > 0, v.isFinite else { continue }
            let shown = (v * 100).rounded() / 100          // the 2-dp price the ticket displays
            guard !tadawulAligned(shown) else { continue }
            parts.append(String(format: "%@ %.2f → place as %.2f (%.2f tick)",
                                label, shown, tadawulRounded(shown), tadawulTick(forPrice: shown)))
        }
        guard !parts.isEmpty else { return nil }
        return "Tadawul tick grid — engine levels off the grid: " + parts.joined(separator: "; ")
             + " (nearest tick; ≤½-tick drift, engine math unchanged)."
    }

    nonisolated static func exitPlaceabilityNote(symbol: String, exit: Double) -> String? {
        guard symbol.uppercased().hasSuffix(".SR"), exit > 0, exit.isFinite else { return nil }
        let shown = (exit * 100).rounded() / 100
        guard !tadawulAligned(shown) else { return nil }
        return String(format: "Tadawul tick grid — exit %.2f is off the grid: place as %.2f (%.2f tick).",
                      shown, tadawulRounded(shown), tadawulTick(forPrice: shown))
    }
}
