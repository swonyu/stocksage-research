import Testing
import Foundation
@testable import StockSage

struct MarketsRefreshIntervalTests {
    @Test func nominalThermalUsesRestIntervals() {
        let result = MarketsView.refreshIntervals(thermal: .nominal)
        #expect(result.streamGap == 30)
        #expect(result.full == 900)
    }

    @Test func fairThermalUsesRestIntervals() {
        let result = MarketsView.refreshIntervals(thermal: .fair)
        #expect(result.streamGap == 30)
        #expect(result.full == 900)
    }

    @Test func seriousThermalDoublesBothIntervals() {
        let result = MarketsView.refreshIntervals(thermal: .serious)
        #expect(result.streamGap == 60)
        #expect(result.full == 1800)
    }

    @Test func criticalThermalDoublesBothIntervals() {
        let result = MarketsView.refreshIntervals(thermal: .critical)
        #expect(result.streamGap == 60)
        #expect(result.full == 1800)
    }
}
