import Testing
@testable import StockSage


struct MarketsSignalBlockCountTests {
    typealias M = MarketsView

    @Test func straddlesTheHalfBoundaryEachBlockGap() {
        #expect(M.signalBlockCount(0.09) == 0)
        // 0.10 -> clamped 0.10 -> *5 = 0.5 exactly -> half AWAY FROM ZERO -> rounds UP -> 1
        #expect(M.signalBlockCount(0.10) == 1)

        // 0.49 -> clamped 0.49 -> *5 = 2.45 -> rounds DOWN -> 2
        #expect(M.signalBlockCount(0.49) == 2)
        // 0.50 -> clamped 0.50 -> *5 = 2.5 exactly -> half away from zero -> rounds UP -> 3
        #expect(M.signalBlockCount(0.50) == 3)

        // 0.89 -> clamped 0.89 -> *5 = 4.45 -> rounds DOWN -> 4
        #expect(M.signalBlockCount(0.89) == 4)
        // 0.90 -> clamped 0.90 -> *5 = 4.5 exactly -> half away from zero -> rounds UP -> 5
        #expect(M.signalBlockCount(0.90) == 5)
    }

    @Test func clampsOutOfRangeInputsBeforeScaling() {
        // -0.5 -> clamp(max(-0.5,0)=0, min(0,1)=0) -> 0 -> *5 = 0 -> 0
        #expect(M.signalBlockCount(-0.5) == 0)
        // 1.5 -> clamp(max(1.5,0)=1.5, min(1.5,1)=1) -> 1 -> *5 = 5 -> 5
        #expect(M.signalBlockCount(1.5) == 5)
    }

    @Test func boundsAreExact() {
        // 0 -> clamped 0 -> *5 = 0 -> 0
        #expect(M.signalBlockCount(0) == 0)
        // 1 -> clamped 1 -> *5 = 5 -> 5
        #expect(M.signalBlockCount(1) == 5)
    }

    @Test func agreesWithTodaysOnSheetPixelCaptures() {
        #expect(M.signalBlockCount(0.55) == 3)
        #expect(M.signalBlockCount(0.39) == 2)
    }
}
