import Testing
@testable import StockSage


private func quote(_ symbol: String, price: Double = 100, isNewListing: Bool) -> StockSageQuoteService.LiveQuote {
    StockSageQuoteService.LiveQuote(symbol: symbol, price: price, previousClose: price, isNewListing: isNewListing)
}

struct StockSageNewListingReconcileTests {
    typealias Store = StockSageStore

    @Test func insertsWhenFeedSaysNewListing() {
        // Empty starting set + a feed quote flagged isNewListing==true -> symbol gets inserted.
        // This is the exact bug being fixed: with refresh() paused, mergeLiveQuotes previously
        // dropped this flag entirely, so a genuinely new listing's badge never appeared.
        let result = Store.reconcileNewListings(current: [], pricedQuotes: ["NEWCO": quote("NEWCO", isNewListing: true)])
        #expect(result.contains("NEWCO"))
    }

    @Test func removesWhenFeedNowSaysFalse() {
        // Symmetric clear: a stale flag from a prior cycle must clear once the feed stops
        // reporting the symbol as new — never left stuck forever.
        let result = Store.reconcileNewListings(current: ["STALE"], pricedQuotes: ["STALE": quote("STALE", isNewListing: false)])
        #expect(!result.contains("STALE"))
    }

    @Test func leavesUnrelatedSymbolsUntouched() {
        // A merge batch that doesn't mention a symbol must not disturb its existing flag —
        // mergeLiveQuotes only ever touches the rows it actually has fresh quotes for.
        let result = Store.reconcileNewListings(current: ["UNTOUCHED"], pricedQuotes: ["OTHER": quote("OTHER", isNewListing: true)])
        #expect(result.contains("UNTOUCHED"))
        #expect(result.contains("OTHER"))
    }

    @Test func neverInsertsWithoutTheFeedSayingSo() {
        // Honesty direction: a quote for a symbol NOT already flagged, reported as
        // isNewListing==false, must never get inferred into the set.
        let result = Store.reconcileNewListings(current: [], pricedQuotes: ["ORDINARY": quote("ORDINARY", isNewListing: false)])
        #expect(result.isEmpty)
    }

    @Test func throttledUserNewListingKeepsFlagWhileRepricedAndOutOfScopeResolveCorrectly() {
        let current: Set<String> = ["THROTTLED_NEW", "REPRICED_NOW_ORDINARY", "OUT_OF_SCOPE_NEW"]
        // This cycle's `quotes` — THROTTLED_NEW and OUT_OF_SCOPE_NEW are both absent (neither was
        // fetched: one throttled by the feed despite being in scope, the other never in scope this
        // cycle). Only REPRICED_NOW_ORDINARY was actually fetched, and the feed now reports it as
        // no longer new.
        let quotes: [String: StockSageQuoteService.LiveQuote] = [
            "REPRICED_NOW_ORDINARY": quote("REPRICED_NOW_ORDINARY", isNewListing: false),
        ]
        let result = Store.reconcileNewListings(current: current, pricedQuotes: quotes)
        #expect(result.contains("THROTTLED_NEW"))          // throttled in-scope symbol: flag survives
        #expect(!result.contains("REPRICED_NOW_ORDINARY"))  // actually re-priced non-new: flag clears
        #expect(result.contains("OUT_OF_SCOPE_NEW"))         // out-of-scope symbol: flag survives
    }

    @Test func mixedBatchReconcilesEachSymbolIndependently() {
        // One batch, three symbols, three different starting states — each must resolve on its
        // own flag, matching the per-quote loop in mergeLiveQuotes/addSymbol.
        let result = Store.reconcileNewListings(
            current: ["ALREADY_FLAGGED_STAYS_TRUE", "WAS_FLAGGED_NOW_CLEARS"],
            pricedQuotes: [
                "ALREADY_FLAGGED_STAYS_TRUE": quote("ALREADY_FLAGGED_STAYS_TRUE", isNewListing: true),
                "WAS_FLAGGED_NOW_CLEARS": quote("WAS_FLAGGED_NOW_CLEARS", isNewListing: false),
                "FRESH_INSERT": quote("FRESH_INSERT", isNewListing: true),
            ]
        )
        #expect(result == ["ALREADY_FLAGGED_STAYS_TRUE", "FRESH_INSERT"])
    }
}
