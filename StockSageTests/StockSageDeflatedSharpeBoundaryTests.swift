import Testing
import Foundation
@testable import StockSage

// MARK: - Deflated-Sharpe moments() nil-boundary (F05 off-by-one companion)
//
// StockSageDeflatedSharpeTests pins moments() nil BELOW the minimum (3 points) and non-nil
// well above it (10 points), but nothing pinned non-nil AT exactly 4 — so an off-by-one to
// `>= 5` / `> 4` would pass silently. moments() feeds the DSR (the campaign's promotion bar),
// so its minimum-sample boundary is worth an exact pin.

struct StockSageDeflatedSharpeBoundaryTests {

    typealias DS = StockSageDeflatedSharpe

    @Test func momentsComputeAtExactlyFourPoints() throws {
        let m = try #require(DS.moments([-1, 0, 0, 1]))   // exactly 4 points → non-nil (off-by-one to `>=5` fails HERE)
        #expect(abs(m.skew) < 1e-9)                        // symmetric ⇒ zero skew
        #expect(DS.moments([-1, 0, 1]) == nil)             // 3 points (non-flat) → nil: the COUNT guard, not variance
    }
}
