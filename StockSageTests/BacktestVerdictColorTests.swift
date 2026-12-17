import Testing
import SwiftUI
@testable import StockSage


struct BacktestVerdictColorTests {
    @Test func insignificantSamplesRenderNeutralRegardlessOfSign() {
        #expect(BacktestVerdict.metricColor(positive: true, significant: false) == DS.Palette.textSecondary)
        #expect(BacktestVerdict.metricColor(positive: false, significant: false) == DS.Palette.textSecondary)
        #expect(BacktestVerdict.metricColor(positive: true, significant: true) == DS.Palette.successSoft)
        #expect(BacktestVerdict.metricColor(positive: false, significant: true) == DS.Palette.dangerSoft)
        // The gate must actually distinguish: neutral ≠ either verdict token.
        #expect(DS.Palette.textSecondary != DS.Palette.successSoft)
        #expect(DS.Palette.textSecondary != DS.Palette.dangerSoft)
    }
}

struct ActionBadgeColorTests {
    @Test func actionBadgesUseLightFillDarkInk() {
        // Every action badge must be a pastel fill with dark ink — the AA pattern the
        // buy/hold badges already used and the sell badge did not (3.41:1 white-on-red).
        for a in [TradeAdvice.Action.strongBuy, .buy, .hold, .reduce, .sell] {
            #expect(MarketsView.actionTextColorForTest(a) == Color(white: 0.06))
        }
        #expect(MarketsView.actionColorForTest(.sell) == DS.Palette.dangerSoft)
        #expect(MarketsView.actionColorForTest(.reduce) == DS.Palette.dangerSoft)
        // .avoid is the one deliberate exception: white text stays on its 22%-white fill.
        #expect(MarketsView.actionTextColorForTest(.avoid) == .white)
    }

    @Test func gateChipsAndDangerSurfacesUsePastelFillDarkInk() {
        #expect(MarketsView.gateChipColor(.blocked) == DS.Palette.dangerSoft)
        #expect(MarketsView.gateChipColor(.blocked) != DS.Palette.danger)
        #expect(MarketsView.badgeInk == Color(white: 0.06))
        #expect(MarketsView.badgeInk == MarketsView.actionTextColorForTest(.sell))
    }
}

struct SignedMetricColorTests {
    @Test func negativeValuesInkDangerSoftNeverDanger() {
        #expect(MarketsView.signedMetricColor(positive: false) == DS.Palette.dangerSoft)
        #expect(MarketsView.signedMetricColor(positive: false) != DS.Palette.danger)
        #expect(MarketsView.signedMetricColor(positive: true) == DS.Palette.successSoft)
        #expect(MarketsView.signedMetricColor(positive: true, positiveColor: .white) == .white)
        #expect(MarketsView.signedMetricColor(positive: false, positiveColor: .white) == DS.Palette.dangerSoft)
        // The seam must actually distinguish the two tokens it is guarding between.
        #expect(DS.Palette.dangerSoft != DS.Palette.danger)
    }
}
