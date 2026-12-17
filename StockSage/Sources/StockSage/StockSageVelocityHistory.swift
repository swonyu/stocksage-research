import Foundation
import Combine

// MARK: - Velocity history (is my opportunity set getting faster/fatter?)
//
// A tiny rolling daily series of the money-velocity summary's weekly-R estimate, plus
// a recent-half-vs-early-half trend (the same shape as the journal's expectancy trend).
// It answers "are the setups the app is surfacing improving over time?" — descriptive
// of the OPPORTUNITY SET, never a forecast. Pure engine + a persisted @MainActor store.

/// SCHEMA VERSION of the numeric metric stored in `VelocitySnapshot.weeklyR`. Two days are
/// comparable ONLY when they were computed on the same basis — the trend/delta readers filter on
/// it. ADDING A CASE is the migration procedure for ANY future change to what `weeklyR` MEANS
/// (netting it, re-basketing it, re-weighting it): bump `current`, never re-interpret a shipped
/// case. Persisted as its RAW Int (see `VelocitySnapshot.metricBasis`), never as the enum, so a
/// row written by a NEWER build can never make this build reject the whole 60-day array.
enum VelocityMetricBasis: Int, Sendable, Equatable, CaseIterable {
    case wholeLaneCadenceV1 = 1
    case topNCadenceV2 = 2
    /// What today's writer stamps; readers compare only rows equal to this.
    nonisolated static let current: VelocityMetricBasis = .topNCadenceV2
}

struct VelocitySnapshot: Codable, Sendable, Equatable {
    let day: String       // "YYYY-MM-DD" (UTC) — one snapshot per day
    let weeklyR: Double    // the day's estimated weekly R (top fast-lane setups)
    // Migration-safe optionals: snapshots persisted before this field decode as nil
    // (Swift synthesizes decodeIfPresent for optionals).
    var bestSymbol: String? = nil
    var fastestSymbol: String? = nil
    /// Migration-safe optional: rows persisted before this field decode as nil, and nil MEANS
    /// `.wholeLaneCadenceV1` — that is literally the code that wrote them. Stored as the raw Int
    /// so an UNRECOGNIZED (future/downgrade) value decodes fine and simply reads as not-current.
    var metricBasis: Int? = nil

    /// nil ⇒ pre-marker row ⇒ v1.
    nonisolated var basisRaw: Int { metricBasis ?? VelocityMetricBasis.wholeLaneCadenceV1.rawValue }
    /// Is this row on the basis today's code computes? Unknown future values ⇒ false (excluded,
    /// never silently compared).
    nonisolated var isCurrentBasis: Bool { basisRaw == VelocityMetricBasis.current.rawValue }
}

struct VelocityChange: Sendable, Equatable {
    let weeklyRDelta: Double
    let bestChangedTo: String?
    let fastestChangedTo: String?
}

struct VelocityHistoryTrend: Sendable, Equatable {
    enum Direction: String, Sendable { case rising, flat, fading }
    let earlyAvg: Double   // mean weekly-R of the first half
    let recentAvg: Double  // mean weekly-R of the most-recent half
    let direction: Direction
    nonisolated var delta: Double { recentAvg - earlyAvg }
}

enum StockSageVelocityHistory {
    /// Append today's snapshot (replacing any existing one for the same day), keep the
    /// series sorted by day, and cap it to the newest `maxDays`. Pure.
    nonisolated static func record(_ series: [VelocitySnapshot], day: String, weeklyR: Double,
                                   bestSymbol: String? = nil, fastestSymbol: String? = nil,
                                   maxDays: Int = 60,
                                   basis: VelocityMetricBasis = .current) -> [VelocitySnapshot] {
        var out = series.filter { $0.day != day }
        out.append(VelocitySnapshot(day: day, weeklyR: weeklyR, bestSymbol: bestSymbol,
                                    fastestSymbol: fastestSymbol, metricBasis: basis.rawValue))
        out.sort { $0.day < $1.day }
        if out.count > Swift.max(1, maxDays) { out = Array(out.suffix(Swift.max(1, maxDays))) }
        return out
    }

    nonisolated static func changeSinceLast(_ series: [VelocitySnapshot]) -> VelocityChange? {
        let s = series.sorted { $0.day < $1.day }
        guard s.count >= 2 else { return nil }
        let prev = s[s.count - 2], cur = s[s.count - 1]
        return VelocityChange(
            weeklyRDelta: lastDelta(series) ?? 0,
            bestChangedTo: (cur.bestSymbol != nil && cur.bestSymbol != prev.bestSymbol) ? cur.bestSymbol : nil,
            fastestChangedTo: (cur.fastestSymbol != nil && cur.fastestSymbol != prev.fastestSymbol) ? cur.fastestSymbol : nil)
    }

    nonisolated static func lastDelta(_ series: [VelocitySnapshot]) -> Double? {
        let s = comparable(series).sorted { $0.day < $1.day }
        guard s.count >= 2 else { return nil }
        return s[s.count - 1].weeklyR - s[s.count - 2].weeklyR
    }

    nonisolated static func comparable(_ series: [VelocitySnapshot]) -> [VelocitySnapshot] {
        series.filter(\.isCurrentBasis)
    }

    /// How many stored days predate the current basis, and the newest of them — so the UI can say
    /// WHY the trend is rebuilding instead of silently rendering nothing.
    nonisolated static func preBasisExcluded(_ series: [VelocitySnapshot]) -> (count: Int, throughDay: String)? {
        let old = series.filter { !$0.isCurrentBasis }
        guard let through = old.map(\.day).max() else { return nil }
        return (old.count, through)
    }

    /// One sentence naming the excluded days, or nil when there are none. Engine-owned so the copy
    /// is testable without a view.
    nonisolated static func preBasisNotice(_ series: [VelocitySnapshot]) -> String? {
        guard let (count, through) = preBasisExcluded(series) else { return nil }
        return "\(count) earlier day\(count == 1 ? "" : "s") through \(through) used the previous weekly-R basis "
            + "(top-N cadence fix) — kept, but not compared against the new basis."
    }

    /// Recent-half mean vs first-half mean of weekly-R, with a flat band. nil under 4 days.
    nonisolated static func trend(_ series: [VelocitySnapshot], band: Double = 0.25) -> VelocityHistoryTrend? {
        let vals = comparable(series).sorted { $0.day < $1.day }.map(\.weeklyR)
        guard vals.count >= 4 else { return nil }
        let half = vals.count / 2
        let early = vals.prefix(half), recent = vals.suffix(vals.count - half)
        let ea = early.reduce(0, +) / Double(early.count)
        let ra = recent.reduce(0, +) / Double(recent.count)
        let dir: VelocityHistoryTrend.Direction = (ra - ea) > band ? .rising : ((ra - ea) < -band ? .fading : .flat)
        return VelocityHistoryTrend(earlyAvg: ea, recentAvg: ra, direction: dir)
    }
}

/// Persisted daily velocity history (UserDefaults JSON). One snapshot per UTC day.
@MainActor
final class StockSageVelocityHistoryStore: ObservableObject {
    static let shared = StockSageVelocityHistoryStore()
    @Published private(set) var series: [VelocitySnapshot] = []
    @Published private(set) var lastError: String?
    private let key: String
    private let defaults: UserDefaults

    /// `defaults`/`key` injectable for the reconciliation tests ONLY (the paper/journal
    /// stores' seam shape) — production uses `.shared` on `.standard`/the v1 key.
    init(defaults: UserDefaults = .standard, key: String = "velocityHistory.v1") {
        self.defaults = defaults
        self.key = key
        load()
    }

    /// Record (or replace) today's snapshot (weekly-R + the day's best/fastest) and persist.
    func record(weeklyR: Double, bestSymbol: String? = nil, fastestSymbol: String? = nil) {
        guard weeklyR.isFinite else {
            lastError = "Opportunity history wasn’t saved because the weekly-R estimate is invalid. Previous history was kept."
            return
        }
        let proposed = StockSageVelocityHistory.record(series, day: Self.dayKey(Date()), weeklyR: weeklyR,
                                                       bestSymbol: bestSymbol, fastestSymbol: fastestSymbol)
        save(proposed)
    }

    var trend: VelocityHistoryTrend? { StockSageVelocityHistory.trend(series) }
    var lastDelta: Double? { StockSageVelocityHistory.lastDelta(series) }
    var change: VelocityChange? { StockSageVelocityHistory.changeSinceLast(series) }

    nonisolated static func dayKey(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private func load() {
        guard let saved = readStoredSeries() else { return }
        series = saved
        lastError = nil
    }

    /// A missing key is a new history. Existing unreadable data must survive for recovery.
    private func readStoredSeries() -> [VelocitySnapshot]? {
        guard let stored = defaults.object(forKey: key) else { return [] }
        guard let data = stored as? Data,
              let decoded = try? JSONDecoder().decode([VelocitySnapshot].self, from: data) else {
            lastError = "Opportunity history couldn’t be read. Its saved data was kept; new snapshots were not saved."
            return nil
        }
        return decoded
    }

    private func save(_ proposed: [VelocitySnapshot]) {
        guard let disk = readStoredSeries() else { return }
        let mine = Set(proposed.map(\.day))
        var merged = proposed
        for d in disk where !mine.contains(d.day) { merged.append(d) }
        merged.sort { $0.day < $1.day }
        if merged.count > 60 { merged = Array(merged.suffix(60)) }
        guard let data = try? JSONEncoder().encode(merged) else {
            lastError = "Opportunity history couldn’t be saved. Previous history was kept."
            return
        }
        defaults.set(data, forKey: key)
        series = merged
        lastError = nil
    }
}
