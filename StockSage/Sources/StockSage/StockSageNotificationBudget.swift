import Foundation

struct StockSageNotificationBudget: Sendable {

    struct AlertRecord: Sendable, Equatable, Codable {
        let at: Date
        let price: Double
    }

    /// Price must move at least this fraction away from the last alerted price before the same
    /// symbol may alert again. 0.5% is wider than typical bid/ask noise on both venues but well
    /// inside a move worth waking someone for.
    nonisolated static let hysteresisFraction = 0.005
    /// Hard quiet period per symbol.
    nonisolated static let symbolCooldown: TimeInterval = 1800      // 30 minutes
    /// Rolling-hour ceiling across ALL symbols.
    nonisolated static let hourlyCap = 8

    private(set) var perSymbol: [String: AlertRecord] = [:]
    private(set) var recentAlerts: [Date] = []
    /// How many pushes the budget has withheld since the last one it allowed. Counts ATTEMPTS and
    /// is pinned as such at StockSageNotificationBudgetTests:104 — deliberately unchanged.
    private(set) var suppressedSinceLastAllowed = 0
    /// DISTINCT `SYMBOL|reason` pairs withheld since the last delivered push. The attempt counter
    /// above is the wrong number to SHOW: the monitor re-evaluates every 180s, so one symbol
    /// sitting inside its 1800s cooldown adds ~20 to it per hour without a single new event. That
    /// inflation gets worse under D1, which deliberately stops latching cap-refused signals. This
    /// is what the Signal-alerts panel renders.
    private(set) var suppressedKeys: Set<String> = []
    var distinctSuppressedCount: Int { suppressedKeys.count }


    private static let defaultsKey = "stocksage.notify.budgetState.v1"

    /// Restore the same price anchors a continuing process uses: cooldown expiry does NOT
    /// expire hysteresis. Only hourly timestamps have a time-only retention rule.
    init(loadingFrom defaults: UserDefaults = .standard, now: Date = Date()) {
        guard let raw = defaults.data(forKey: Self.defaultsKey),
              let decoded = try? JSONDecoder().decode(Persisted.self, from: raw) else { return }
        // ponytail: one anchor per ever-alerted symbol, matching live memory; prune only if
        // an explicit hysteresis-expiry policy is also applied to the running budget.
        perSymbol = decoded.perSymbol
        recentAlerts = decoded.recentAlerts.filter { now.timeIntervalSince($0) <= 3600 }
    }

    /// Write-through. Called after every state change; the blob is a few hundred bytes.
    func save(to defaults: UserDefaults = .standard) {
        let blob = Persisted(perSymbol: perSymbol, recentAlerts: recentAlerts)
        guard let data = try? JSONEncoder().encode(blob) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    private struct Persisted: Codable {
        let perSymbol: [String: AlertRecord]
        let recentAlerts: [Date]
    }

    // MARK: - Pure decision (no state mutation — trivially testable)

    /// Why a push was refused, or nil when it is allowed. Returning a REASON rather than a Bool
    /// so the caller can surface an honest explanation instead of a silent drop.
    enum Refusal: String, Sendable, Equatable {
        case hourlyCapReached
        case symbolCoolingDown
        case priceHasNotMovedEnough
    }

    nonisolated static func refusal(last: AlertRecord?,
                                    alertsInLastHour: Int,
                                    price: Double,
                                    now: Date) -> Refusal? {
        if alertsInLastHour >= hourlyCap { return .hourlyCapReached }
        guard let last else { return nil }                       // first alert for this symbol
        if now.timeIntervalSince(last.at) < symbolCooldown { return .symbolCoolingDown }
        guard last.price > 0 else { return nil }
        let move = abs(price - last.price) / abs(last.price)
        return move < hysteresisFraction ? .priceHasNotMovedEnough : nil
    }

    /// Alerts inside the rolling hour ending at `now`.
    nonisolated static func countWithinHour(_ timestamps: [Date], now: Date) -> Int {
        timestamps.filter { now.timeIntervalSince($0) <= 3600 }.count
    }

    // MARK: - Stateful use

    /// Ask permission for one push, returning WHY it was refused (nil = allowed). Callers that
    /// must tell a GLOBAL capacity refusal apart from a per-symbol brake use this; `allow` is the
    /// Bool-only wrapper every existing caller keeps using.
    mutating func refuse(symbol: String, price: Double, now: Date = Date()) -> Refusal? {
        recentAlerts.removeAll { now.timeIntervalSince($0) > 3600 }
        let key = symbol.uppercased()
        let refusal = Self.refusal(last: perSymbol[key],
                                   alertsInLastHour: Self.countWithinHour(recentAlerts, now: now),
                                   price: price, now: now)
        if let refusal {
            suppressedSinceLastAllowed += 1
            suppressedKeys.insert("\(key)|\(refusal.rawValue)")
        }
        return refusal
    }

    /// Ask permission for one push. Mutates only the suppression counters on refusal.
    mutating func allow(symbol: String, price: Double, now: Date = Date()) -> Bool {
        refuse(symbol: symbol, price: price, now: now) == nil
    }

    nonisolated static func shouldAdvanceBaseline(after refusal: Refusal?) -> Bool {
        refusal != .hourlyCapReached
    }

    mutating func record(symbol: String, price: Double, now: Date = Date()) {
        perSymbol[symbol.uppercased()] = AlertRecord(at: now, price: price)
        recentAlerts.append(now)
        suppressedSinceLastAllowed = 0
        suppressedKeys.removeAll()
    }

    mutating func clear(symbol: String) { perSymbol.removeValue(forKey: symbol.uppercased()) }
}
