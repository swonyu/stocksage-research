import Foundation


nonisolated struct StockSageCatalystRecordCache: Codable, Sendable, Equatable {
    nonisolated struct Record: Codable, Sendable, Equatable {
        nonisolated enum Status: String, Codable, Sendable {
            case dateKnown, projected, notApplicable, unchecked
        }

        /// Always uppercased on construction so the same ticker never splits into two
        /// entries by case (StockSageStore.userSymbols/ideas keys are uppercase too).
        let symbol: String
        /// nil means "asked, provider returned no catalyst" — the honest negative. This is
        /// never synthesized; it only ever reflects what the provider actually returned.
        /// For `status == .projected` this is the PROJECTED date, never an announced one.
        let earningsDate: Date?
        let checkedAt: Date
        let source: String
        var status: Status
        /// The provider's own confirmation flag, when it has one (Yahoo's `isEarningsDateEstimate`
        /// inverted; legacy observations from providers without a flag may carry `false`). `nil`
        /// when no source supplied a flag at all.
        var confirmed: Bool?
        /// Upper bound of a provider-supplied date RANGE (Yahoo's 2-element `earningsDate`), or the
        /// ±7-day projection window's upper bound for `status == .projected`. `nil` for a single
        /// exact date (EODHD calendar) or when nothing dated is known.
        var dateRangeEnd: Date?
        var sourcesAsked: [String]
        var projectionBasis: String?
        var credentialRevision: String?

        init(symbol: String, earningsDate: Date?, checkedAt: Date, source: String,
             status: Status = .unchecked, confirmed: Bool? = nil, dateRangeEnd: Date? = nil,
             sourcesAsked: [String] = [], projectionBasis: String? = nil, credentialRevision: String? = nil) {
            self.symbol = symbol.uppercased()
            self.earningsDate = earningsDate
            self.checkedAt = checkedAt
            self.source = source
            self.status = status
            self.confirmed = confirmed
            self.dateRangeEnd = dateRangeEnd
            self.sourcesAsked = sourcesAsked
            self.projectionBasis = projectionBasis
            self.credentialRevision = credentialRevision
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            symbol = try c.decode(String.self, forKey: .symbol)
            earningsDate = try c.decodeIfPresent(Date.self, forKey: .earningsDate)
            checkedAt = try c.decode(Date.self, forKey: .checkedAt)
            source = try c.decode(String.self, forKey: .source)
            status = try c.decodeIfPresent(Status.self, forKey: .status) ?? .unchecked
            confirmed = try c.decodeIfPresent(Bool.self, forKey: .confirmed)
            dateRangeEnd = try c.decodeIfPresent(Date.self, forKey: .dateRangeEnd)
            sourcesAsked = try c.decodeIfPresent([String].self, forKey: .sourcesAsked) ?? []
            projectionBasis = try c.decodeIfPresent(String.self, forKey: .projectionBasis)
            credentialRevision = try c.decodeIfPresent(String.self, forKey: .credentialRevision)
        }
    }

    var entries: [Record]
    var savedAt: Date

    // MARK: Thin file I/O (Application Support)

    nonisolated static func diskURL() -> URL? {
        guard let dir = try? FileManager.default.url(for: .applicationSupportDirectory,
                                                     in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        return dir.appendingPathComponent("stocksage_research_catalyst_records_v1.json")
    }

    /// `url` overrides the real Application Support location — used by tests to round-trip
    /// through a temp directory instead of touching the real disk cache.
    nonisolated static func load(from url: URL? = nil) -> StockSageCatalystRecordCache? {
        guard let url = url ?? diskURL(), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(StockSageCatalystRecordCache.self, from: data)
    }

    nonisolated func save(to url: URL? = nil) {
        guard let url = url ?? Self.diskURL(), let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
