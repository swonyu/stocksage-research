import Testing
import Foundation
@testable import StockSage


struct MarketsFirstScanCaptionTests {
    typealias M = MarketsView

    @Test func firesOnlyDuringTheFirstEverScanWithPositiveProgress() {
        let text = M.firstScanProgressCaption(isLoadingIdeas: true, ideasUpdated: nil, progress: (current: 5, total: 20))
        #expect(text == "First scan in progress — 5 of 20 names analyzed; best-so-far, order may change.")
    }

    @Test func nilWhenNotLoading() {
        #expect(M.firstScanProgressCaption(isLoadingIdeas: false, ideasUpdated: nil, progress: (current: 5, total: 20)) == nil)
    }

    @Test func nilOnceABoardHasEverCommitted() {
        // ideasUpdated non-nil = a re-scan, not the first-ever scan — the "re-scan in progress"
        // line (MarketsView's ideasUpdated block) already covers this case; this caption must
        // stay silent so the two never say the same thing twice.
        let committed = Date(timeIntervalSince1970: 1_000_000)
        #expect(M.firstScanProgressCaption(isLoadingIdeas: true, ideasUpdated: committed, progress: (current: 5, total: 20)) == nil)
    }

    @Test func nilWithNoProgressTuple() {
        #expect(M.firstScanProgressCaption(isLoadingIdeas: true, ideasUpdated: nil, progress: nil) == nil)
    }

    @Test func nilWhenTotalIsZero() {
        // Guarded `p.total > 0` — a (0, 0) tuple (never genuinely emitted by the store, but the
        // guard exists) must not render "0 of 0 names analyzed" as if that meant anything.
        #expect(M.firstScanProgressCaption(isLoadingIdeas: true, ideasUpdated: nil, progress: (current: 0, total: 0)) == nil)
    }
}
