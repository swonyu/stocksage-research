import Testing
import Foundation
@testable import StockSage

// MARK: - Universe + catalog search (pure)
// (Named distinctly from `StockSageUniverseTests` in StockSageTests.swift, which
// covers `worldwide`; this one covers the discovery `catalog` + `search`.)

struct StockSageUniverseCatalogTests {
    typealias U = StockSageUniverse

    @Test func catalogAndWorldwideAreTheSameDedupedSetPostPromotion() {
        let coreSyms = Set(U.worldwide.map { $0.symbol.uppercased() })
        let catSyms = Set(U.catalog.map { $0.symbol.uppercased() })
        #expect(catSyms == coreSyms)                       // same underlying set post-promotion
        #expect(U.catalog.count == U.worldwide.count)       // same size
        #expect(catSyms.count == U.catalog.count)          // catalog is deduped (no repeats)
        #expect(coreSyms.count == U.worldwide.count)        // worldwide is deduped too
    }

    @Test func searchRanksExactThenPrefixThenSubstring() {
        #expect(U.search("AAPL").first?.symbol == "AAPL")              // exact match first
        #expect(U.search("aap").contains { $0.symbol == "AAPL" })       
        #expect(!U.search("BTC-USD").contains { $0.symbol == "BTC-USD" })   // crypto NOT discoverable
        #expect(U.search("A", limit: 5).count <= 5)                    // bounded by limit
        #expect(U.search("").isEmpty)                                  // empty query → nothing
        #expect(U.search("ZZZZNOPE").isEmpty)                          // no match → nothing
    }
}
