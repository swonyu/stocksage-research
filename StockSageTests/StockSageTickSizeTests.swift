import Testing
import Foundation
@testable import StockSage

@MainActor
struct StockSageTickSizeTests {
    typealias T = StockSageTickSize

    // Every band boundary STRADDLED: the last price of one band and the first of the next.
    @Test func tickBandsMatchTheSourcedTableAtEveryBoundary() {
        #expect(T.tadawulTick(forPrice: 24.99) == 0.01)
        #expect(T.tadawulTick(forPrice: 25.00) == 0.02)
        #expect(T.tadawulTick(forPrice: 49.98) == 0.02)
        #expect(T.tadawulTick(forPrice: 50.00) == 0.05)
        #expect(T.tadawulTick(forPrice: 99.95) == 0.05)
        #expect(T.tadawulTick(forPrice: 100.00) == 0.10)
        #expect(T.tadawulTick(forPrice: 249.90) == 0.10)
        #expect(T.tadawulTick(forPrice: 250.00) == 0.20)
        #expect(T.tadawulTick(forPrice: 499.80) == 0.20)
        #expect(T.tadawulTick(forPrice: 500.00) == 0.50)
    }

    // Hand-derived roundings: 28.63 in the 0.02 band → 28.63/0.02 = 1431.5 → nearest even
    // consideration irrelevant (rounded() = 1432) → 28.64. 101.37 in the 0.10 band → 101.4.
    @Test func roundsToTheNearestPlaceableTick() {
        #expect(abs(T.tadawulRounded(28.63) - 28.64) < 1e-9)
        #expect(abs(T.tadawulRounded(101.37) - 101.4) < 1e-9)
        #expect(abs(T.tadawulRounded(9.876) - 9.88) < 1e-9)     // 0.01 band
        #expect(T.tadawulAligned(28.64))
        #expect(!T.tadawulAligned(28.63))
        #expect(T.tadawulAligned(101.4))
    }

    // The advisory fires ONLY for .SR AND only when a leg's DISPLAYED (2-dp) price is off-grid;
    // the engine's own numbers are quoted, the placeable equivalents suggested, drift disclosed.
    @Test func placeabilityNoteFiresOnlyForMisalignedTadawulLegs() {
        // Non-.SR: always nil (US ticks at $0.01 — any 2-dp price places).
        #expect(T.placeabilityNote(symbol: "AAPL", entry: 187.334, stop: 180.111, target: 200.999) == nil)
        // .SR, all legs aligned: nil (no noise on a clean plan).
        #expect(T.placeabilityNote(symbol: "2222.SR", entry: 28.64, stop: 27.50, target: 31.20) == nil)
        // .SR with a misaligned stop: fires, names the leg, suggests 28.64 and the leg's band tick.
        let note = T.placeabilityNote(symbol: "2222.SR", entry: 29.00, stop: 28.63, target: 31.20)
        #expect(note != nil)
        #expect(note!.contains("stop 28.63 → place as 28.64 (0.02 tick)"))
        #expect(!note!.contains("target 31.20 →"))     // aligned legs are not listed
    }

    @Test func evaluatesLegsAtDisplayPrecisionWithPerLegTicks() {
        #expect(T.placeabilityNote(symbol: "4001.SR", entry: 23.456, stop: 19.784, target: 24.999) == nil)
        let one = T.placeabilityNote(symbol: "2222.SR", entry: 29.00, stop: 28.634, target: 31.20)
        #expect(one != nil)
        #expect(one!.contains("stop 28.63 → place as 28.64 (0.02 tick)"))
        let cross = T.placeabilityNote(symbol: "1120.SR", entry: 49.97, stop: nil, target: 52.03)
        #expect(cross != nil)
        #expect(cross!.contains("entry 49.97 → place as 49.98 (0.02 tick)"))
        #expect(cross!.contains("target 52.03 → place as 52.05 (0.05 tick)"))
    }

    @Test func tadawulSessionLineAppearsForTrendingSRNames() {
        let sr = StockSageExecutionTiming.sessionNote(action: .buy, regime: .bullTrend, symbol: "2222.SR")
        #expect(sr != nil)
        #expect(sr!.contains("Sun–Thu"))
        #expect(sr!.contains("10:00–15:00"))
        let usSession = StockSageExecutionTiming.sessionNote(action: .buy, regime: .bullTrend, symbol: "AAPL")
        #expect(usSession != nil && !usSession!.contains("Sun–Thu"))
        #expect(StockSageExecutionTiming.sessionNote(action: .buy, regime: .range, symbol: "2222.SR") == nil)
    }

    @Test func exitPlaceabilityNoteFiresOnlyForOffGridSRExits() {
        #expect(T.exitPlaceabilityNote(symbol: "AAPL", exit: 33.01) == nil)     // not .SR
        #expect(T.exitPlaceabilityNote(symbol: "2222.SR", exit: 33.00) == nil)  // aligned
        #expect(T.exitPlaceabilityNote(symbol: "2222.SR", exit: 23.456) == nil) // 2-dp 23.46 placeable in 0.01 band
        let n1 = T.exitPlaceabilityNote(symbol: "2222.SR", exit: 33.01)
        #expect(n1 != nil)
        #expect(n1!.contains("33.01") && n1!.contains("33.00") && n1!.contains("0.02 tick"))
        let n2 = T.exitPlaceabilityNote(symbol: "2222.SR", exit: 100.07)
        #expect(n2 != nil)
        #expect(n2!.contains("100.07") && n2!.contains("100.10") && n2!.contains("0.10 tick"))
    }
}
