import Testing
@testable import StockSage

struct MarketsPriceFlashDirectionTests {
    typealias Flash = PriceFlash

    @Test func straddleAtEqualPriceFlashesNothing() {
        #expect(Flash.direction(from: 100, to: 100) == nil)
        // Straddle either side of equal — one cent below and above the boundary really do flash.
        #expect(Flash.direction(from: 99.99, to: 100) == .up)
        #expect(Flash.direction(from: 100.01, to: 100) == .down)
    }

    @Test func risingPriceFlashesUp() {
        #expect(Flash.direction(from: 150, to: 155.25) == .up)
    }

    @Test func fallingPriceFlashesDown() {
        #expect(Flash.direction(from: 305, to: 300) == .down)
    }

    @Test func eitherSideMissingFlashesNothing() {
        #expect(Flash.direction(from: nil, to: 100) == nil)
        #expect(Flash.direction(from: 100, to: nil) == nil)
        #expect(Flash.direction(from: nil, to: nil) == nil)
    }
}
