import Foundation

// MARK: - The catalyst chain: one honest next-earnings answer per tracked equity
//
// Pure orchestration — no direct network access, no singleton. Every provider is an injected
// async closure so a test can stub "Yahoo nil, project from history" / "no history stage" /
// "fewer than 3 history dates" without ever touching the network (STANDING RULES: tests must
// never hit the network). `StockSageStore` is the only real caller; it wires `yahooCalendar` to
// Yahoo calendarEvents and admits Yahoo quarter-end history only for non-US equities.
nonisolated enum StockSageCatalystChain {
    enum Answer<T> { case answered(T), unavailable }

    /// The chain's answer for one symbol, shaped to drop straight into a
    /// `StockSageCatalystRecordCache.Record`.
    struct Outcome: Sendable, Equatable {
        let earningsDate: Date?
        let dateRangeEnd: Date?
        let confirmed: Bool?
        let status: StockSageCatalystRecordCache.Record.Status
        let source: String
        let sourcesAsked: [String]
        let projectionBasis: String?
        let anySourceAnswered: Bool
    }

    /// Runs the Massive/Benzinga → Yahoo → optional history chain for ONE equity symbol (the
    /// caller has already excluded non-equities, which go straight to `.notApplicable` without
    /// calling this at all).
    /// `now` gates a stale date the SAME way `StockSageStore.earningsRefreshOutcome` always has:
    /// more than a day in the past is not a usable "next" catalyst, so the chain falls through to
    /// its next step rather than reporting a report that already happened.
    /// `history` returns nil when that stage does not exist (US after provider retirement),
    /// `.unavailable` when an admitted source did not answer, and `.answered` only for an actual
    /// Yahoo fiscal-quarter-end observation.
    static func resolve(
        now: Date,
        stillValid: () -> Bool = { true },
        massiveCalendar: () async -> Answer<StockSageMassiveEarnings.Row?> = { .unavailable },
        yahooCalendar: () async -> Answer<StockSageEarnings.EarningsCalendarInfo?>,
        history: (() async -> Answer<[Date]>)?
    ) async -> Outcome {
        var sourcesAsked: [String] = []
        var anySourceAnswered = false

        func active() -> Bool { !Task.isCancelled && stillValid() }
        func unchecked() -> Outcome {
            Outcome(earningsDate: nil, dateRangeEnd: nil, confirmed: nil, status: .unchecked,
                    source: "—", sourcesAsked: sourcesAsked, projectionBasis: nil,
                    anySourceAnswered: anySourceAnswered)
        }

        guard active() else { return unchecked() }
        let massiveAnswer = await massiveCalendar()
        guard active() else { return unchecked() }
        if case .answered(let row) = massiveAnswer {
            anySourceAnswered = true
            sourcesAsked.append(StockSageMassiveEarnings.source)
            if let row, row.date.timeIntervalSince(now) > -86_400 {
                // Provider-estimated dates remain explicitly unconfirmed calendar observations,
                // not the app's separate median-gap history projection (.projected).
                return Outcome(earningsDate: row.date, dateRangeEnd: nil, confirmed: row.confirmed,
                               status: .dateKnown, source: StockSageMassiveEarnings.source,
                               sourcesAsked: sourcesAsked, projectionBasis: nil, anySourceAnswered: true)
            }
        }

        guard active() else { return unchecked() }
        let yahooAnswer = await yahooCalendar()
        guard active() else { return unchecked() }
        if case .answered(let info) = yahooAnswer {
            anySourceAnswered = true
            sourcesAsked.append("yahoo calendarEvents")
            if let info, info.date.timeIntervalSince(now) > -86_400 {
                return Outcome(earningsDate: info.date, dateRangeEnd: info.dateRangeEnd,
                              confirmed: !info.isEstimate, status: .dateKnown,
                              source: "yahoo calendarEvents", sourcesAsked: sourcesAsked,
                              projectionBasis: nil, anySourceAnswered: anySourceAnswered)
            }
        }

        guard active() else { return unchecked() }
        guard let history else { return unchecked() }
        let historyAnswer = await history()
        guard active() else { return unchecked() }
        if case .answered(let pastDates) = historyAnswer {
            anySourceAnswered = true
            sourcesAsked.append("earnings history")
            if let projection = StockSageCatalystProjection.project(history: pastDates, unitLabel: "quarter ends"),
               projection.date.timeIntervalSince(now) > -86_400 {
                return Outcome(earningsDate: projection.date, dateRangeEnd: projection.dateRangeEnd,
                              confirmed: nil, status: .projected, source: "projection",
                              sourcesAsked: sourcesAsked, projectionBasis: projection.basis,
                              anySourceAnswered: anySourceAnswered)
            }
        }

        return unchecked()
    }
}
