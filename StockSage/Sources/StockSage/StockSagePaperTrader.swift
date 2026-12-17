import Foundation
import Combine


enum StockSagePaperTrader {

    /// Open a PAPER trade from a freshly-generated idea. Long-only (the app is long-biased; stops and
    /// targets are long-side): returns nil unless the action is buy-side AND a stop+target exist AND
    /// the risk is defined (entry above stop). No fabrication on missing data — nil means "not a paper
    /// candidate", handled by the caller. `entry` is kept GROSS (the idea's quote); the round-trip cost
    /// is netted in at the exit, exactly as `StockSageBacktester.runTrades` does.
    static func open(from idea: StockSageIdea, at openDate: Date,
                     nominalRisk: Double = 100) -> TradeRecord? {
        let a = idea.advice
        guard a.action == .strongBuy || a.action == .buy else { return nil }
        guard let stop = a.stopPrice, let target = a.targetPrice else { return nil }
        let entry = idea.price
        let risk = entry - stop
        guard entry > 0, risk > 0 else { return nil }   // a long's stop sits below entry → defined risk
        // Nominal fixed-risk sizing so the reused $ analytics are sensible; R is the scale-free truth.
        let shares = Swift.max(1, (nominalRisk / risk).rounded())
        return TradeRecord(symbol: idea.symbol, side: .long, entry: entry, stop: stop,
                           target: target, shares: shares, openedAt: openDate,
                           note: "paper (auto)", conviction: a.conviction)
    }

    /// Mark each OPEN long paper trade to the given symbol's history and close any that crossed
    /// stop / target / the time-stop backstop. PURE + deterministic (dates come from the bars, no
    /// `Date.now`). Exit selection is delegated to `StockSageBacktester.simulateExit`; the round-trip
    /// cost is recorded separately from the gross `exitPrice`, so `TradeRecord.realizedR`
    /// matches the backtester even when costs exceed the exit proceeds.
    /// A trade whose symbol ≠ this history, that is already closed, or that has no bar after `openedAt`
    /// is returned UNCHANGED (still open — honesty: no new data ⇒ no close).
    static func markToMarket(_ open: [TradeRecord], history: StockSagePriceHistory,
                             costs: StockSageNetEdge.CostAssumption,
                             maxHoldingBars: Int = 63) -> [TradeRecord] {
        let dates = history.dates, opens = history.opens, highs = history.highs
        let lows = history.lows, closes = history.closes
        let n = closes.count
        guard n > 0, opens.count == n, highs.count == n, lows.count == n, dates.count == n else { return open }
        let costFactor = Swift.max(0, costs.roundTripBps) / 10_000   // × entry ⇒ per-share round-trip cost
        return open.map { t in
            guard t.isOpen, t.side == .long,
                  t.symbol.uppercased() == history.symbol.uppercased(),
                  t.target != nil else { return t }
            // First bar STRICTLY after the open — no look-ahead onto the entry bar itself.
            guard let startIdx = dates.firstIndex(where: { $0 > t.openedAt }) else { return t }
            guard startIdx > 0 else { return t }
            var pos = t
            let entryBarClose = closes[startIdx - 1]
            if entryBarClose > 0 {
                let ratio = pos.entry / entryBarClose
                if ratio > 1.5 || ratio < 0.67 {
                    pos.rebase(dividingBy: ratio)
                }
            }
            let (exitIdx, grossExit, outcome) = StockSageBacktester.simulateExit(
                entryIdx: startIdx, stop: pos.stop, target: pos.target ?? .infinity,
                opens: opens, highs: highs, lows: lows, closes: closes, n: n,
                mode: .timeStop(maxBars: maxHoldingBars))
            guard outcome != .openAtEnd else { return pos }   // neither level nor time-stop reached → hold (rebased fields persist)
            var closed = pos
            closed.exitPrice = grossExit
            closed.modeledPaperCostPerShare = costFactor * pos.entry
            closed.closedAt = dates[exitIdx]
            return closed
        }
    }

    /// One forward step: mark existing open trades to their latest history and open new paper trades
    /// for long-actionable ideas that don't already have an open position. Returns the closes to apply
    /// and the new trades to add — PURE (no I/O); the store persists them. Dedup: at most one open paper
    /// trade per symbol.
    static func step(current: [TradeRecord], ideas: [StockSageIdea],
                     histories: [String: StockSagePriceHistory], openDate: Date,
                     costsFor: (String) -> StockSageNetEdge.CostAssumption,
                     nominalRisk: Double = 100, maxHoldingBars: Int = 63)
        -> (closes: [TradeRecord], opens: [TradeRecord]) {
        // 1. Mark-to-market every currently-open trade against its own symbol's history.
        var closes: [TradeRecord] = []
        for t in current where t.isOpen {
            guard let h = histories[t.symbol] ?? histories[t.symbol.uppercased()] else { continue }
            if let u = markToMarket([t], history: h, costs: costsFor(t.symbol),
                                    maxHoldingBars: maxHoldingBars).first, u != t {
                closes.append(u)
            }
        }
        // Symbols that remain open after this step's closes — don't double-open into them.
        let closedIds = Set(closes.filter { !$0.isOpen }.map(\.id))
        let stillOpen = Set(current.filter { $0.isOpen && !closedIds.contains($0.id) }
                                    .map { $0.symbol.uppercased() })
        // 2. Open new paper trades for long-actionable ideas without an open position.
        var opens: [TradeRecord] = []
        var openedThisStep = Set<String>()
        for idea in ideas {
            let sym = idea.symbol.uppercased()
            guard !stillOpen.contains(sym), !openedThisStep.contains(sym) else { continue }
            if let t = open(from: idea, at: openDate, nominalRisk: nominalRisk) {
                opens.append(t)
                openedThisStep.insert(sym)
            }
        }
        return (closes, opens)
    }

    /// FORWARD, out-of-sample, net-of-cost read on the paper record — the campaign's milestone metric
    /// (DSR > 0.95) applied forward. All from the CLOSED paper trades' realized R (already net-of-cost).
    /// nil under 4 closed-with-R (moments needs ≥4). The per-trade Sharpe matches StockSageBacktester's
    /// convention (mean ÷ SAMPLE stdev); `trials: 1` ⇒ DSR == PSR — a forward OOS test of the
    /// already-selected strategy incurs no NEW selection bias, so no haircut is honest.
    nonisolated static func forwardStats(_ trades: [TradeRecord]) -> PaperForwardStats? {
        let rs = trades.filter { !$0.isOpen }.compactMap { $0.realizedR }
        guard let m = StockSageDeflatedSharpe.moments(rs) else { return nil }   // nil ⇒ <4 closed-with-R
        let n = rs.count
        let avgR = rs.reduce(0, +) / Double(n)
        let variance = rs.reduce(0) { $0 + ($1 - avgR) * ($1 - avgR) } / Double(n - 1)   // sample (n−1)
        let sd = variance.squareRoot()
        let sharpe = sd > 0 ? avgR / sd : 0
        let d = StockSageDeflatedSharpe.deflated(observedSharpe: sharpe, nTrades: n,
                                                 skew: m.skew, kurtosis: m.kurtosis,
                                                 trials: 1, varTrialSharpe: 0)
        let wins = rs.filter { $0 > 0 }.count
        return PaperForwardStats(closed: n, winRate: Double(wins) / Double(n), avgR: avgR,
                                 sharpe: sharpe, deflated: d,
                                 health: StockSageJournal.systemHealth(trades))
    }

    /// Honest framing for any surface that shows the paper track record.
    nonisolated static let caveat =
        "Retained legacy paper history. Automatic entries, marking and exits have stopped. "
        + "Historical fills retain their original net-of-cost and stop/target/time-stop assumptions; "
        + "these are not the owner's real trades and do not feed win-rate calibration."

    nonisolated static func scoreboard(_ trades: [TradeRecord],
                                       latestClose: [String: Double],
                                       firstBarAt: [String: Date] = [:],
                                       markAsOf: [String: Date] = [:]) -> PaperForwardScoreboard? {
        let realized = trades.filter { !$0.isOpen }.compactMap { $0.realizedR }
        var full = realized
        var marked = 0
        // PROVENANCE OF THE MARKS. Each mark is a DAILY CLOSE as of its own bar's date — NOT a live
        // price and not the scan clock. On a weekend, a holiday, or a cache-served symbol
        // (StockSageScanChunking.isCacheFreshForToday accepts a bar up to HistoryCache.isStale's
        // 7 days) that close can be a week old. Carry the OLDEST dated mark plus a count of marks
        // that arrived with no date, so every surface DATES this bound instead of calling it a
        // current price. Unknown stays unknown — never a guessed or substituted date.
        var oldestAsOf: Date?
        var unknownAsOf = 0
        for t in trades where t.isOpen && t.side == .long {
            guard let c = latestClose[t.symbol.uppercased()], c > 0, t.entry != t.stop else { continue }
            // Opened BEFORE this symbol's oldest bar => the entry basis is unverifiable (see above).
            if let first = firstBarAt[t.symbol.uppercased()], t.openedAt < first { continue }
            full.append((c - t.entry) / (t.entry - t.stop))   // unrealized R at the latest close
            marked += 1
            if let asOf = markAsOf[t.symbol.uppercased()] {
                oldestAsOf = oldestAsOf.map { Swift.min($0, asOf) } ?? asOf
            } else {
                unknownAsOf += 1
            }
        }
        guard full.count >= 4 else { return nil }
        func avg(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }
        func win(_ a: [Double]) -> Double { a.isEmpty ? 0 : Double(a.filter { $0 > 0 }.count) / Double(a.count) }
        return PaperForwardScoreboard(realizedN: realized.count, realizedAvgR: avg(realized),
                                      realizedWinRate: win(realized), fullN: full.count,
                                      fullAvgR: avg(full), fullWinRate: win(full), openMarked: marked,
                                      oldestMarkAsOf: oldestAsOf, marksWithUnknownAsOf: unknownAsOf)
    }
}

/// A bias-corrected forward read on the paper book (see `StockSagePaperTrader.scoreboard`). Two
/// bounds — closed-only realized R, and the full book with still-open longs marked to their latest
/// close — that bracket the truth. Labeled PAPER + "unrealized marks lean optimistic" at any surface.
struct PaperForwardScoreboard: Sendable, Equatable {
    let realizedN: Int          // closed trades with a defined R (the biased lower bound's basis)
    let realizedAvgR: Double
    let realizedWinRate: Double
    let fullN: Int              // realized + open-marked (the optimistic upper bound's basis)
    let fullAvgR: Double
    let fullWinRate: Double
    let openMarked: Int
    /// Oldest BAR DATE among the still-open marks — nil when no marked open carried a date. The marks
    /// are daily closes, so this is the honest as-of for the full-book bound; a surface that cannot
    /// read a date here must say the age is unverified rather than implying a live price.
    let oldestMarkAsOf: Date?
    /// How many of `openMarked` arrived with NO bar date. > 0 ⇒ the book may be older than
    /// `oldestMarkAsOf` suggests, and the surface must disclose that rather than round it off.
    let marksWithUnknownAsOf: Int
    /// Fraction of the evaluable book that has actually RESOLVED (closed). Low ⇒ the closed-only read
    /// is heavily selection-biased and the full-book mark carries most of the weight.
    nonisolated var resolvedFrac: Double { fullN > 0 ? Double(realizedN) / Double(fullN) : 0 }
}

/// A FORWARD, out-of-sample, net-of-cost read on the paper track record — the campaign's milestone
/// metric (DSR > 0.95) applied to the accumulating paper record. Distinct from the strategy backtest's
/// HISTORICAL DSR: this is genuinely forward (the bars that closed each trade did not exist when the
/// rules were frozen), so `trials: 1` (no selection-bias haircut) is honest ⇒ DSR == PSR. All fields
/// derive from the CLOSED paper trades' realized R (already net-of-cost). Labeled PAPER at any surface.
struct PaperForwardStats: Sendable, Equatable {
    let closed: Int
    let winRate: Double
    let avgR: Double
    let sharpe: Double                            // per-trade mean ÷ sample-stdev (matches the backtester)
    let deflated: StockSageDeflatedSharpe.Result  // psr/dsr on the FORWARD R-series
    let health: SystemHealth?
    /// dsr > 0.95 — the milestone bar, measured FORWARD/out-of-sample on paper (honest "unproven"
    /// until enough paper trades resolve).
    nonisolated var passesForwardBar: Bool { deflated.passes }
}

// MARK: - Persisted PAPER-trade store (separate from the real journal — never conflated)

@MainActor
final class StockSagePaperTradeStore: ObservableObject {
    static let shared = StockSagePaperTradeStore()

    @Published private(set) var trades: [TradeRecord] = []
    @Published private(set) var lastError: String?
    @Published private(set) var hasLoadedRecords = false
    /// DISTINCT from the journal's "stocksage.journal.v1" — paper and real never share storage.
    private let key: String
    private let defaults: UserDefaults
    private var deletions: StockSageRecordDeletions { .init(defaults: defaults, recordKey: key) }
    var enabled = false

    /// `defaults`/`key` are injectable ONLY so tests can isolate storage in an ephemeral suite;
    /// production (`.shared`) uses `.standard` + the paper key, byte-identical to a fixed private init.
    init(defaults: UserDefaults = .standard, key: String = "stocksage.papertrades.v1") {
        self.defaults = defaults
        let ownership = Result { try StockSageRecordWriter.require(defaults) }
        self.key = key
        load()
        if case .failure(let error) = ownership, lastError == nil { lastError = error.localizedDescription }
    }

    var open: [TradeRecord] { trades.filter { $0.isOpen } }
    var canWrite: Bool { hasLoadedRecords && (try? StockSageRecordWriter.require(defaults)) != nil }
    var closed: [TradeRecord] { trades.filter { !$0.isOpen } }

    // Reused analytics (labeled PAPER at the eventual UI) — the same honest machinery the real journal uses.
    var stats: JournalStats { StockSageJournal.stats(trades) }
    var edgeStats: JournalEdge { StockSageJournal.edge(trades) }
    var systemHealth: SystemHealth? { StockSageJournal.systemHealth(trades) }
    var rDistribution: RDistribution? { StockSageJournal.rDistribution(trades) }
    var expectancyCI: ExpectancyCI? { StockSageJournal.expectancyConfidence(trades) }
    var equityRisk: JournalRisk? { StockSageJournal.equityRisk(trades) }
    /// The FORWARD net-of-cost milestone read (DSR/PSR) on the paper record — the honest "is the engine
    /// actually good, going forward?" gauge. nil until ≥4 paper trades have closed.
    var forwardStats: PaperForwardStats? { StockSagePaperTrader.forwardStats(trades) }

    /// The BIAS-CORRECTED forward scoreboard — recomputed each scan from the scan's histories (needs
    /// current prices to mark still-open trades, so it is nil until a scan has run this session).
    @Published private(set) var scoreboard: PaperForwardScoreboard?

    /// Recompute the scoreboard from the latest per-symbol closes (the scan's histories). Called from
    /// `StockSageStore.updatePaperTrades` where those histories are in hand.
    /// No default on `firstBarAt` deliberately: the one live call site must not be able to forget
    /// the basis check and silently reintroduce the fabricated mark.
    func updateScoreboard(latestClose: [String: Double], firstBarAt: [String: Date],
                          markAsOf: [String: Date]) {
        guard hasLoadedRecords else { scoreboard = nil; return }
        scoreboard = StockSagePaperTrader.scoreboard(trades, latestClose: latestClose,
                                                     firstBarAt: firstBarAt, markAsOf: markAsOf)
    }

    func hasOpen(symbol: String) -> Bool {
        trades.contains { $0.isOpen && $0.symbol.uppercased() == symbol.uppercased() }
    }

    func add(_ t: TradeRecord) {
        let before = trades
        trades.insert(t, at: 0)
        if !save() { trades = before }
    }

    /// Replace an open trade with its closed version (matched by id) — the mark-to-market apply.
    func applyClose(_ closed: TradeRecord) {
        guard let i = trades.firstIndex(where: { $0.id == closed.id }) else { return }
        let before = trades
        trades[i] = closed
        if !save() { trades = before }
    }

    func apply(closes: [TradeRecord], opens: [TradeRecord]) {
        guard !closes.isEmpty || !opens.isEmpty else { return }
        let before = trades
        for c in closes {
            guard let i = trades.firstIndex(where: { $0.id == c.id }) else { continue }
            trades[i] = c
        }
        trades.insert(contentsOf: opens.reversed(), at: 0)
        if !save() { trades = before }
    }

    // Deletions retain per-ID intent while preserving unrelated foreign records.
    func remove(_ id: UUID) { _ = save(removing: [id]) }
    func reset() { _ = save(clearAll: true) }

    private func load() {
        do {
            let decoded = try deletions.read(TradeRecord.self)
            trades = decoded.filter { !deletions.contains($0.id) }
            hasLoadedRecords = true
            lastError = nil
        } catch {
            hasLoadedRecords = false
            lastError = "Paper history unavailable: couldn't read the saved trades. Existing data was preserved."
        }
    }

    private func save(removing: Set<UUID> = [], clearAll: Bool = false) -> Bool {
        do { try StockSageRecordWriter.require(defaults) }
        catch { lastError = error.localizedDescription; return false }
        guard let disk = try? deletions.read(TradeRecord.self) else {
            hasLoadedRecords = false
            scoreboard = nil
            lastError = "Couldn't read the saved paper history; no records were changed."; return false
        }
        let removed = clearAll ? Set((trades + disk).map(\.id)) : removing
        var records = trades.filter { !removed.contains($0.id) && !deletions.contains($0.id) }
        var ids = Set(records.map(\.id))
        for d in disk where !removed.contains(d.id) && !deletions.contains(d.id) {
            if let i = records.firstIndex(where: { $0.id == d.id }) {
                if !d.isOpen { records[i] = d }
            } else if ids.insert(d.id).inserted {
                records.append(d)
            }
        }
        // Preserve persisted history; only newly requested opens can be rejected.
        // Use reconciled records so a close and reopen in one batch remains valid.
        let diskIDs = Set(disk.map(\.id))
        var openSymbols = Set(records.filter { diskIDs.contains($0.id) && $0.isOpen }
            .map { $0.symbol.uppercased() })
        var rejectedOpen = false
        records.removeAll { record in
            guard record.isOpen, !diskIDs.contains(record.id) else { return false }
            guard openSymbols.insert(record.symbol.uppercased()).inserted else {
                rejectedOpen = true
                return true
            }
            return false
        }
        guard let data = try? JSONEncoder().encode(records) else {
            lastError = "Couldn't encode the paper history; the previous saved records were kept."; return false
        }
        do { try deletions.mark(removed) }
        catch { lastError = error.localizedDescription; return false }
        defaults.set(data, forKey: key)
        trades = records
        hasLoadedRecords = true
        scoreboard = nil // a cached scoreboard cannot describe the previous book after a mutation
        lastError = rejectedOpen
            ? "A new paper position was skipped because that symbol is already open. Saved history was preserved."
            : nil
        return true
    }
}


struct WeeklyPaperDigest: Sendable, Equatable {
    let thisCloses: Int
    let thisWins: Int
    let thisNetR: Double
    let lastCloses: Int
    let lastWins: Int
    let lastNetR: Double
}

extension StockSagePaperTrader {
    nonisolated static func weeklyDigest(_ trades: [TradeRecord], asOf now: Date,
                                         calendar: Calendar = .current) -> WeeklyPaperDigest? {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now),
              let lastWeek = calendar.dateInterval(of: .weekOfYear,
                                                   for: thisWeek.start.addingTimeInterval(-1))
        else { return nil }
        func bucket(_ i: DateInterval) -> (n: Int, w: Int, r: Double) {
            var n = 0, w = 0
            var r = 0.0
            for t in trades {
                guard let c = t.closedAt, i.contains(c), let rr = t.realizedR else { continue }
                n += 1
                if rr > 0 { w += 1 }
                r += rr
            }
            return (n, w, r)
        }
        let a = bucket(thisWeek), b = bucket(lastWeek)
        guard a.n > 0 || b.n > 0 else { return nil }
        return WeeklyPaperDigest(thisCloses: a.n, thisWins: a.w, thisNetR: a.r,
                                 lastCloses: b.n, lastWins: b.w, lastNetR: b.r)
    }
}
