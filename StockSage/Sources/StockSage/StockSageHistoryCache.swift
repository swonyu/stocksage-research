import Foundation


nonisolated struct StockSageHistoryCache: Codable, Sendable, Equatable {
    /// Bumped when the on-disk shape or its semantics change; a file whose version != current
    /// decodes to nil (one clean re-fetch), never a partial / guessed read (the `isNewListing`
    /// precedent in `StockSageQuoteCache`).
    // v1 truncated away the starting observation of the active 252-period momentum guard.
    // Re-fetch that disposable cache rather than changing genuine short-history behavior.
    static let currentSchemaVersion = 2
    /// Longest active daily lookback (252 periods) plus its starting observation.
    static let defaultMaxBars = 253

    /// Codable mirror of `StockSagePriceHistory` (which is only Sendable/Equatable, not Codable).
    /// Parallel arrays stay equal-length (enforced at build time); newest LAST, as the source.
    nonisolated struct Entry: Codable, Sendable, Equatable {
        let symbol: String
        let dates: [Date]
        let opens: [Double]
        let highs: [Double]
        let lows: [Double]
        let closes: [Double]
        let volumes: [Double]
        var priceSource: StockSagePriceSource? = nil

        var isUsable: Bool {
            let n = closes.count
            return n > 0 && dates.count == n && opens.count == n && highs.count == n
                && lows.count == n && volumes.count == n
                && dates.allSatisfy { StockSageScanChunking.utcDayKey($0) != nil }
        }
    }

    var schemaVersion: Int
    var entries: [Entry]
    var savedAt: Date

    // MARK: Build (pure) — trim + universe eviction

    /// Build a cache from a completed `fetchHistories` result. Keeps only the last `maxBars`
    /// bars per symbol (older trimmed) and DROPS symbols not in `universe` (uppercased) so a
    /// rotating / shrinking universe cannot leak storage. Rows with unequal parallel-array
    /// lengths are skipped, never repaired-by-guess. Entries are symbol-sorted so equality and
    /// the on-disk bytes are deterministic (stable tests, stable diffs).
    static func from(histories: [String: StockSagePriceHistory], universe: Set<String>,
                     savedAt: Date, maxBars: Int = defaultMaxBars) -> StockSageHistoryCache {
        let entries = histories.values.compactMap { h -> Entry? in
            guard universe.contains(h.symbol.uppercased()) else { return nil }
            let n = h.closes.count
            guard n > 0, h.dates.count == n, h.opens.count == n, h.highs.count == n,
                  h.lows.count == n, h.volumes.count == n else { return nil }   // malformed → skip, never guess
            let k = Swift.max(0, maxBars)
            let entry = Entry(symbol: h.symbol,
                         dates: Array(h.dates.suffix(k)),  opens:  Array(h.opens.suffix(k)),
                         highs: Array(h.highs.suffix(k)),  lows:   Array(h.lows.suffix(k)),
                         closes: Array(h.closes.suffix(k)), volumes: Array(h.volumes.suffix(k)),
                         priceSource: h.priceSource)
            return entry.isUsable ? entry : nil
        }.sorted { $0.symbol < $1.symbol }
        return StockSageHistoryCache(schemaVersion: currentSchemaVersion, entries: entries, savedAt: savedAt)
    }

    /// Reconstruct the `[symbol: StockSagePriceHistory]` map (uppercased keys) for consumers.
    func priceHistories() -> [String: StockSagePriceHistory] {
        var out: [String: StockSagePriceHistory] = [:]
        for e in entries where e.isUsable {
            out[e.symbol.uppercased()] = StockSagePriceHistory(
                symbol: e.symbol, dates: e.dates, opens: e.opens, highs: e.highs,
                lows: e.lows, closes: e.closes, volumes: e.volumes, priceSource: e.priceSource)
        }
        return out
    }

    // MARK: Staleness (honesty floor)

    /// A symbol's cached history is STALE when its newest bar is more than `maxAgeDays` full
    /// calendar days before `asOf` (≈ 5 trading days at the default 7). Computed from the raw
    /// time interval (timezone-independent, so it can't flake across machines). Stale history
    /// is fine for a backtest (inherently historical) but must NOT back a "fresh idea" presented
    /// as current. Returns true (stale) for an unknown or empty symbol — absence is not freshness.
    func isStale(symbol: String, asOf: Date, maxAgeDays: Int = 7) -> Bool {
        guard let e = entries.first(where: { $0.symbol.uppercased() == symbol.uppercased() }),
              e.isUsable, let newest = e.dates.last else { return true }
        return Self.isStale(newest: newest, asOf: asOf, maxAgeDays: maxAgeDays)
    }

    static func isStale(newest: Date, asOf: Date, maxAgeDays: Int = 7) -> Bool {
        let age = asOf.timeIntervalSince(newest)
        guard age.isFinite, age >= 0 else { return true }
        return floor(age / 86_400) > Double(maxAgeDays)
    }

    // MARK: Thin file I/O (Application Support) — mirrors StockSageQuoteCache

    nonisolated static func diskURL(
        isRunningTests: Bool = StockSageStore.isRunningTests,
        resolveApplicationSupport: () -> URL? = {
            try? FileManager.default.url(for: .applicationSupportDirectory,
                                         in: .userDomainMask, appropriateFor: nil, create: true)
        }
    ) -> URL? {
        guard !isRunningTests else { return nil }
        guard let dir = resolveApplicationSupport() else { return nil }
        return dir.appendingPathComponent("stocksage_research_history_cache.json")
    }

    /// Validate schema, timestamp bounds, and parallel arrays before cache reuse.
    /// A corrupt disposable cache is rejected; the next scan can fetch it again.
    nonisolated static func decode(_ data: Data) -> StockSageHistoryCache? {
        guard let cache = try? JSONDecoder().decode(StockSageHistoryCache.self, from: data),
              cache.schemaVersion == currentSchemaVersion,
              StockSageScanChunking.utcDayKey(cache.savedAt) != nil,
              cache.entries.allSatisfy(\.isUsable) else { return nil }
        return cache
    }

    /// `url` overrides the real Application Support location for temp-file tests.
    nonisolated static func load(from url: URL? = nil) -> StockSageHistoryCache? {
        guard let url = url ?? diskURL(), let data = try? Data(contentsOf: url) else { return nil }
        return decode(data)
    }

    nonisolated func save(to url: URL? = nil) {
        guard StockSageScanChunking.utcDayKey(savedAt) != nil, entries.allSatisfy(\.isUsable),
              let url = url ?? Self.diskURL(), let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func saveSerialized(to url: URL? = nil) async {
        guard let url = url ?? Self.diskURL() else { return }
        await CacheWriter.shared.write(self, to: url)
    }

    /// PURE non-shrink merge decision (unit-testable without disk — mirrors `cancelSaveDecision`'s
    /// separation). Given the on-disk cache (nil if none) and the candidate about to be written,
    /// returns what should ACTUALLY be written: the candidate unchanged, EXCEPT when disk holds a
    /// SAME-UTC-day cache whose symbols are not a subset of the candidate's — then merge (candidate
    /// wins per-symbol) so a smaller same-day write can never drop names a larger same-day write
    /// already persisted. Different-day or subset-disk → candidate as-is (a new day legitimately
    /// replaces; a superset candidate needs no merge).
    nonisolated static func nonShrinkMerge(disk: StockSageHistoryCache?, candidate: StockSageHistoryCache) -> StockSageHistoryCache {
        guard let disk else { return candidate }
        let diskKeys = Set(disk.priceHistories().keys), candKeys = Set(candidate.priceHistories().keys)
        guard let diskDay = StockSageScanChunking.utcDayKey(disk.savedAt),
              let candidateDay = StockSageScanChunking.utcDayKey(candidate.savedAt), diskDay == candidateDay,
              !diskKeys.isSubset(of: candKeys) else { return candidate }
        let merged = disk.priceHistories().merging(candidate.priceHistories()) { _, new in new }
        // The union of both symbol sets IS the valid universe (each side was already universe-filtered).
        return StockSageHistoryCache.from(histories: merged, universe: diskKeys.union(candKeys), savedAt: candidate.savedAt)
    }

    /// Serial funnel for all HistoryCache writes (see `saveSerialized`). Actor isolation makes the
    /// read-merge-write one indivisible, ordered operation — two detached scan savers can neither
    /// reorder nor interleave, so a same-day cache is never shrunk by a late-landing smaller write.
    actor CacheWriter {
        static let shared = CacheWriter()
        func write(_ candidate: StockSageHistoryCache, to url: URL) {
            StockSageHistoryCache.nonShrinkMerge(
                disk: StockSageHistoryCache.load(from: url), candidate: candidate
            ).save(to: url)
        }
    }

    // MARK: Panel builder for the net-cost sim (offline validation)

    /// Build a `StockSageNetCostSim.Panel` from cached histories, aligned on the DATE axis
    /// SHARED by every included symbol (set intersection — correct across holidays / late
    /// listings; no look-ahead, no fabricated bars). `industryOf` groups symbols for the
    /// industry-relative demeaning. Returns nil when fewer than 2 symbols or fewer than 2
    /// shared dates survive (nothing to simulate) — never a padded or guessed panel.
    static func panel(from histories: [String: StockSagePriceHistory],
                      industryOf: (String) -> Int) -> StockSageNetCostSim.Panel? {
        let syms = histories.keys.sorted()
        guard syms.count >= 2 else { return nil }
        var shared: Set<Int>? = nil
        var keysBySymbol: [String: [Int]] = [:]
        for s in syms {
            guard let h = histories[s], h.dates.count == h.closes.count else { return nil }
            let keys = h.dates.compactMap(StockSageScanChunking.utcDayKey)
            guard keys.count == h.dates.count else { return nil }
            keysBySymbol[s] = keys
            let ds = Set(keys)
            shared = shared.map { $0.intersection(ds) } ?? ds
        }
        let days = (shared ?? []).sorted()
        guard days.count >= 2 else { return nil }
        var returns: [[Double]] = []
        var industry: [Int] = []
        for s in syms {
            guard let h = histories[s], let keys = keysBySymbol[s] else { return nil }
            var byDate: [Int: Double] = [:]
            for (key, close) in zip(keys, h.closes) { byDate[key] = close }
            let closes = days.map { byDate[$0] ?? Double.nan }
            guard closes.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
            let r = (1..<closes.count).map { closes[$0] / closes[$0 - 1] - 1 }
            guard r.allSatisfy(\.isFinite) else { return nil }
            returns.append(r)
            industry.append(industryOf(s))
        }
        return StockSageNetCostSim.Panel(returns: returns, industry: industry)
    }
}
