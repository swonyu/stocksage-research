#if os(macOS)
import SwiftUI


struct StockSageMenuBarLabel: View {
    @ObservedObject var store: StockSageStore

    var body: some View {
        // Published state only: the top-ranked board symbol, or the bare glyph.
        if let top = store.ideas.first, !store.isSampleData {
            Label(top.symbol, systemImage: "chart.line.uptrend.xyaxis")
        } else {
            Image(systemName: "chart.line.uptrend.xyaxis")
        }
    }
}

struct StockSageMenuBarContent: View {
    @ObservedObject var store: StockSageStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let provenance = StockSageSpokenProvenance.ageClause(
            isSampleData: store.isSampleData, loadedFromCache: store.loadedFromCache,
            asOf: store.closeableQuoteAsOf ?? store.quoteAsOf, now: Date())
        if !provenance.isEmpty {
            // Trim the leading space and the wrapping parens the spoken form carries.
            Text(provenance.trimmingCharacters(in: CharacterSet(charactersIn: " ()")))
        }

        if store.ideas.isEmpty {
            Text("No ideas yet — run Find ideas in the app")
        } else {
            ForEach(store.ideas.prefix(3), id: \.symbol) { idea in
                let name = StockSageTadawulNames.name(for: idea.symbol).map { " — \($0.english)" } ?? ""
                Text("\(idea.symbol)\(name): \(idea.advice.action.rawValue)")
            }
            Text("Board order — estimates and sizing in the app, not advice.")
        }

        Divider()
        Button("Open StockSage") {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
        }
        Button("Quit StockSage") { NSApp.terminate(nil) }
    }
}
#endif
