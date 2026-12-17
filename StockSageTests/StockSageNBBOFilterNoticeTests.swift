import Testing
import Foundation
@testable import StockSage

@Suite("NBBO — filtered-side notice")
@MainActor
struct StockSageNBBOFilterNoticeTests {

    private typealias V = StockSageNBBOView
    private let nasdaq: [Int64: StockSageMassiveTicks.Exchange] = [
        12: StockSageMassiveTicks.Exchange(id: 12, mic: "XNAS", acronym: "NASDAQ")
    ]

    @Test func filterOffNeverSuppressesASide() {
        #expect(V.filteredSideNotice(nasdaqOnly: false, exchanges: [:], exchange: nil) == nil)
        #expect(V.filteredSideNotice(nasdaqOnly: false, exchanges: nasdaq, exchange: 99) == nil)
    }

    // The defect, pinned: filter on + reference missing must say the attribution is UNAVAILABLE,
    // not that the side failed the test. The two sentences make different claims.
    @Test func anUnloadedReferenceReadsUnavailableNotRejected() {
        let notice = V.filteredSideNotice(nasdaqOnly: true, exchanges: [:], exchange: 12)
        #expect(notice == "Nasdaq attribution unavailable")
        #expect(notice != "No Nasdaq-attributed side")
    }

    @Test func aLoadedReferenceStillAnswersTheVenueQuestion() {
        #expect(V.filteredSideNotice(nasdaqOnly: true, exchanges: nasdaq, exchange: 12) == nil)
        #expect(V.filteredSideNotice(nasdaqOnly: true, exchanges: nasdaq, exchange: 99) == "No Nasdaq-attributed side")
        // An absent exchange id on a LOADED reference is a genuine negative, not an outage.
        #expect(V.filteredSideNotice(nasdaqOnly: true, exchanges: nasdaq, exchange: nil) == "No Nasdaq-attributed side")
    }
}
