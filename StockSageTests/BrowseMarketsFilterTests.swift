import Testing
import Foundation
@testable import StockSage

@MainActor
struct BrowseMarketsFilterTests {
    typealias F = BrowseMarketsView.AssetFilter

    @Test func availableFiltersDropPermanentlyEmptyClasses() {
        let avail = BrowseMarketsView.availableFilters
        #expect(avail.contains(.all))
        #expect(avail.contains(.stocks))
        #expect(avail.contains(.etf))          // QQQ/TLT — NASDAQ-listed, ETF group label
        #expect(avail.contains(.index))        // ^TASI.SR — Tadawul's own index
        #expect(!avail.contains(.fx))           
    }

    // The static classifier itself, pinned on hand-built symbols (never via the catalog).
    @Test func staticClassifierMatchesEachClassBySuffixRule() {
        func sym(_ s: String, market: String = "M") -> StockSageSymbol {
            StockSageSymbol(symbol: s, market: market)
        }
        #expect(BrowseMarketsView.matches(sym("USDSAR=X"), filter: .fx))
        #expect(BrowseMarketsView.matches(sym("^TASI.SR"), filter: .index))
        #expect(BrowseMarketsView.matches(sym("QQQ", market: "ETFs (broad)"), filter: .etf))
        #expect(BrowseMarketsView.matches(sym("AAPL"), filter: .stocks))
        #expect(!BrowseMarketsView.matches(sym("^TASI.SR"), filter: .stocks))   // index ≠ stock
        #expect(BrowseMarketsView.matches(sym("ANY"), filter: .all))
        // Crypto has no home class any more: a -USD symbol matches only `all`. Pinned so that
        // re-adding a crypto case later has to be a deliberate act, not an accident.
        #expect(!BrowseMarketsView.matches(sym("BTC-USD"), filter: .stocks))
        #expect(!BrowseMarketsView.matches(sym("BTC-USD"), filter: .fx))
        #expect(!BrowseMarketsView.matches(sym("BTC-USD"), filter: .index))
        #expect(!BrowseMarketsView.matches(sym("BTC-USD"), filter: .etf))
    }
}
