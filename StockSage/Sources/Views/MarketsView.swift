import UniformTypeIdentifiers
import SwiftUI
#if os(iOS)
import WidgetKit
#endif
import UserNotifications   // permission read for the price-alerts denied banner

struct MarketsView: View {
    private static let worldwideEquityCount = StockSageUniverse.worldwide
        .filter { StockSageAllocation.assetClass($0.symbol) == "Equity" }.count

    @State private var selectedPrimarySection: MarketSection
    @State private var libraryNavigationPath: [MarketSection]
    private var section: MarketSection {
        selectedPrimarySection == .library ? (libraryNavigationPath.last ?? .library) : selectedPrimarySection
    }
    @State private var weekPresentation = StockSageResearchModesPanel.Presentation(horizon: .week)
    @State private var fortnightPresentation = StockSageResearchModesPanel.Presentation(horizon: .fortnight)
    @ObservedObject private var researchHistory: StockSageResearchHistory

    @State private var desktopPortfolioPage: StockSageDesktop.PortfolioPage = .holdings
    @State private var desktopBriefingExpanded = false
    @State private var pendingModelSettingsReveal: UUID?
    @AppStorage("marketsCatalystsModelSettingsExpanded") private var catalystModelSettingsExpanded = false
    @AppStorage(AppSettings.Keys.offlineOnly) private var feedOfflineOnly = false
    @AppStorage(AppSettings.Keys.webAccess) private var feedWebAccess = false
    /// Bumped by AppSettings on every webAccess/offlineOnly change. The live stream's publication
    /// loop stops itself when policy turns external access off, so the restart key must observe
    /// policy or that stop is terminal for the session.
    @AppStorage(AppSettings.Keys.policyRevision) private var policyRevision = ""
    @Environment(\.dynamicTypeSize) private var workspaceTypeSize

    @AppStorage("marketsWatchSort") private var sort: MarketSort = .feed
    @State private var showBrowseMarkets = false
    typealias IdeaSort = StockSageIdeaProjection.Sort
    // Default to money-velocity (EV per day) — the "fastest money" objective: a quick small edge
    // compounds faster than a slow large one. (Existing users keep whatever they last picked.)
    @AppStorage("marketsIdeaSort") private var ideaSort: IdeaSort = .velocity
    @AppStorage("marketsIdeasNotesExpanded") private var ideasNotesExpanded = false
    /// Hide ideas below this conviction (0 = show all).
    @AppStorage("marketsIdeaMinConv") private var ideaMinConv = 0.0
    typealias IdeaFilter = StockSageIdeaProjection.Filter
    @AppStorage("marketsIdeaFilter") private var ideaFilter: IdeaFilter = .all
    /// Live name filter over the ideas list (by symbol / market).
    @State private var ideaSearch = ""

    @AppStorage("velocityCryptoHoldDays") private var cryptoHoldDays = VelocityHoldDays.defaults.crypto
    @AppStorage("velocityEquityHoldDays") private var equityHoldDays = VelocityHoldDays.defaults.equity
    private var velocityHolds: VelocityHoldDays { VelocityHoldDays(crypto: cryptoHoldDays, equity: equityHoldDays) }
    /// FASTMONEY_BACKLOG #7 — which fast-lane board(s) to show. Defaults to Both (the new
    /// split-board layout replaces the old single blended top-3 list, per the backlog's intent).
    enum FastLaneBoard: String, CaseIterable, Identifiable {
        case both = "Both", crypto = "Crypto", equities = "Equities"
        var id: String { rawValue }
    }
    @AppStorage("marketsFastLaneBoard") private var fastLaneBoard: FastLaneBoard = .both
    @ObservedObject private var velocityHistory: StockSageVelocityHistoryStore

    @ScaledMetric(relativeTo: .caption2) private var mvFont7: CGFloat = 7
    @ScaledMetric(relativeTo: .caption2) private var mvFont8: CGFloat = 8
    @ScaledMetric(relativeTo: .caption2) private var mvFont9: CGFloat = 9
    @ScaledMetric(relativeTo: .caption) private var mvFont10: CGFloat = 10
    @ScaledMetric(relativeTo: .caption) private var mvFont11: CGFloat = 11
    // 11.5 gets its own token (not rounded into mvFont11) so the "Find ideas" button keeps its
    // exact pre-Dynamic-Type visible size at the default text setting.
    @ScaledMetric(relativeTo: .callout) private var mvFont11_5: CGFloat = 11.5
    @ScaledMetric(relativeTo: .callout) private var mvFont12: CGFloat = 12
    // 12.5 gets its own token (not rounded into mvFont12 or mvFont13) for the same reason as
    // mvFont11_5 — it is ideaMetric's value-text size and must keep its exact pre-Dynamic-Type
    // rendered size at the default text setting.
    @ScaledMetric(relativeTo: .body) private var mvFont12_5: CGFloat = 12.5
    @ScaledMetric(relativeTo: .body) private var mvFont13: CGFloat = 13
    @ScaledMetric(relativeTo: .body) private var mvFont14: CGFloat = 14
    @ScaledMetric(relativeTo: .headline) private var mvFont15: CGFloat = 15
    @ScaledMetric(relativeTo: .headline) private var mvFont16: CGFloat = 16
    @ScaledMetric(relativeTo: .headline) private var mvFont17: CGFloat = 17
    @ScaledMetric(relativeTo: .headline) private var mvFont18: CGFloat = 18
    @ScaledMetric(relativeTo: .title2) private var mvFont20: CGFloat = 20
    @ScaledMetric(relativeTo: .title2) private var mvFont22: CGFloat = 22

    // Ideas type roles: readable body/caveats, distinct values and quieter metadata.
    // Base sizes stay stable; each role follows its matching Dynamic Type text style.
    private var fontSheetTitle: CGFloat { mvFont20 }
    private var fontCardTitle: CGFloat { mvFont15 }
    private var fontSectionHeader: CGFloat { mvFont15 }
    private var fontMetricValue: CGFloat { mvFont15 }
    /// Caveats, honesty labels and provenance. Deliberately ONE STEP ABOVE fontChipLabel:
    /// these strings are the product's differentiator, and at 9-10pt they rendered smaller
    /// than the descriptive copy they qualify. Never below 11.
    private var fontCaveat: CGFloat { mvFont13 }
    private var fontChipLabel: CGFloat { mvFont11 }
    private var fontMetricLabel: CGFloat { mvFont11 }

    private static let barPinsLabelWidth: Bool = {
        #if os(iOS)
        return false
        #else
        return true
        #endif
    }()

    /// Shared so the stacked (iPhone) and side-by-side (macOS) layouts can never drift apart.
    static let holdAnchorHelp = "Anchor for each idea's estimated hold — the engine adjusts per setup (target distance ÷ typical daily move, clamped 0.4–3× this value). A shorter anchor biases the hold estimate down but the per-idea adjustment can override it."

    #if os(iOS)
    /// One full-width hold-anchor stepper. The label keeps its own line so it can never be
    /// compressed into per-character wrapping the way the side-by-side pair was.
    private func holdStepper(value: Binding<Double>, range: ClosedRange<Double>,
                             label: String, unit: String) -> some View {
        Stepper(value: value, in: range, step: 1) {
            Text("\(label) \(Int(value.wrappedValue))\(unit)")
                .font(.system(size: mvFont9)).foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("\(label) hold anchor, days")
    }
    #endif

    @ViewBuilder private func explainer(_ text: String) -> some View {
        #if os(iOS)
        DisclosureGroup {
            Text(text)
                .font(.system(size: mvFont9)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        } label: {
            Text("How this works")
                .font(.system(size: mvFont9, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .tint(.secondary)
        .accessibilityHint(text)
        #else
        Text(text)
            .font(.system(size: mvFont9)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        #endif
    }

    /// Market-group label as the iPhone shows it. Drops the universe-cohort suffix
    /// ("US Consumer Discretionary (2000-expansion)" → "US Consumer Discretionary"): the tag
    /// records which scan cohort a name entered from, which is bookkeeping, not a fact anyone
    /// trades on — and on a 402pt screen it was consuming the half of the label that actually
    /// identifies the sector, truncating it to "US Consumer D…". macOS keeps the full string,
    /// and VoiceOver still reads it, so nothing is lost from the data — only from the pixels.
    static func phoneMarketLabel(_ market: String) -> String {
        #if os(iOS)
        guard let open = market.lastIndex(of: "("), market.hasSuffix(")") else { return market }
        let trimmed = market[..<open].trimmingCharacters(in: .whitespaces)
        // Never return empty: a label that is ONLY a parenthetical keeps its original text.
        return trimmed.isEmpty ? market : trimmed
        #else
        return market
        #endif
    }

    private enum IdeaSpace {
        static let chipH: CGFloat = 8    // tinted-chip horizontal inset (was 7 and 8)
        static let chipV: CGFloat = 3    // tinted-chip vertical inset (was 3 and 4)
        static let chipGap: CGFloat = 8  // gap between chips / badge-row items (was 10 and 6)
        static let stack: CGFloat = 8    // intra-card vertical rhythm (was 10)
        static let cardPad: CGFloat = 12 // card inset (was 10)
        static let section: CGFloat = 12 // sheet root vertical rhythm (was 10)
    }

    @ObservedObject private var store: StockSageStore
    @ObservedObject private var aiAssessments: StockSageAIAssessments
    @ObservedObject private var portfolio: StockSagePortfolio
    @State private var holdingEntry = StockSagePortfolioHoldingsView.EntryDraft()
    @ObservedObject private var journal: StockSageJournalStore
    @ObservedObject private var paperStore: StockSagePaperTradeStore
    @ObservedObject private var live: StockSageLiveStream
    @ObservedObject private var notificationRouter: StockSageNotificationRouter
    /// Watchlist add-symbol field (track any global ticker beyond the universe).
    @State private var newWatchSymbol = ""
    /// Local error for the watchlist add box only. Populated from store.addSymbolError after
    /// addWatchSymbol() completes, then displayed here — NOT from store.addSymbolError directly,
    /// so browse-sheet add failures (which also set store.addSymbolError) never bleed into
    /// this box. Cleared when the browse sheet opens/closes.
    @State private var watchlistAddError: String? = nil
    /// Tapped idea → per-symbol detail sheet (full advice + larger sparkline + backtest).
    private var selectedIdea: StockSageIdea? {
        get { detailEvidence.selection }
        nonmutating set { detailEvidence.selection = newValue }
    }
    #if os(iOS)
    /// iPhone detail-sheet detent — medium first so the board stays visible while stepping prev/next.
    @State private var detailDetent: PresentationDetent = .medium
    #endif
    @State private var ideasCopied = false
    /// Feedback state for the sheet's pinned-bar "Copy plan" button — mirrors the ideasCopied
    /// pattern (2s revert). Reset on sheet dismiss via .onChange(of: selectedIdea).
    @State private var planCopied = false
    /// Kelly position-sizer inputs (interactive, no fetch).
    @State private var kellyWinRate = "55"
    @State private var kellyPayoff = "2.0"
    @State private var kellyAccount = "10000"
    /// Trade-journal add form (inline; no sheet to avoid presentation races).
    @State private var showAddTrade = false
    @State private var journalDataFeedback: String?
    @State private var showIOSSettings = false
    @State private var showFeedDiagnostics = false
    /// Insider activity for the OPEN idea sheet only — fetched on demand (3 SEC hops per symbol),
    /// never swept across the board.
    @StateObject private var detailEvidence = IdeaDetailEvidence(
        fetchBenzinga: { await StockSageBenzingaClient.shared.snapshot(for: $0, now: Date()) },
        benzingaIsCurrent: { StockSageBenzingaClient.shared.isCurrent($0) })
    @AppStorage("stocksage.liveStream") private var liveStreamEnabled = true
    @AppStorage("stocksage.massive.credentialRevision") private var massiveCredentialRevision = ""
    /// The socket subscribes to the whole market. Membership changes update its local
    /// publication selection; only the toggle or credential revision should restart it.
    /// Carries the policy revision, not a recomputed copy of the policy predicate: the authoritative
    /// test is `ToolPolicy.isExternalAllowed`, which folds in more than the two stored flags, so
    /// duplicating it here could drift. Any policy change bumps the revision, which re-runs the task
    /// and lets the guard below make the real decision.
    private var streamSubscriptionKey: String {
        liveStreamEnabled ? massiveCredentialRevision + "|" + policyRevision : ""
    }

    private struct PersonalQuoteRefreshKey: Hashable {
        let symbols: Set<String>
        let policyRevision: String
        let credentialRevision: String
    }

    private var personalQuoteRefreshKey: PersonalQuoteRefreshKey {
        .init(symbols: Set(StockSageStore.trackedSymbols(board: [], watchlist: store.userSymbols,
            portfolio: portfolio.positions.map(\.symbol), journalOpen: journal.open.map(\.symbol))),
            policyRevision: policyRevision, credentialRevision: massiveCredentialRevision)
    }

    @AppStorage("stocksage.autoRefresh") private var autoRefreshEnabled = true

    nonisolated static func refreshIntervals(thermal: ProcessInfo.ThermalState) -> (streamGap: Int, full: Int) {
        let stressed = thermal == .serious || thermal == .critical
        return stressed ? (streamGap: 60, full: 1800) : (streamGap: 30, full: 900)
    }

    @State private var showRestoreImporter = false
    @State private var draftSymbol = ""
    @State private var draftSide: TradeRecord.Side = .long
    @State private var draftEntry = ""
    @State private var draftStop = ""
    @State private var draftTarget = ""
    @State private var draftShares = ""
    @State private var draftNote = ""
    /// The idea's conviction when this draft was prefilled FROM an idea (nil for a manual trade) —
    /// recorded on the TradeRecord so the journal can calibrate conviction→win-rate from real fills.
    @State private var draftConviction: Double? = nil
    /// Optional realized-cost capture: the price the plan quoted vs. the actual fill, at entry.
    /// Measurement only — never a P&L input (see TradeRecord.entrySlippageBps).
    @State private var draftPlannedEntry = ""
    @State private var draftEntryFill = ""
    /// Inline close-a-trade: the open trade being closed + its exit-price field.
    @State private var closingTradeID: UUID?
    @State private var closeExitText = ""
    /// Optional realized-cost capture at exit — mirrors draftPlannedEntry/draftEntryFill.
    @State private var closePlannedExitText = ""
    @State private var closeExitFillText = ""
    @State private var pendingJournalDeleteID: UUID?
    @AppStorage("marketsSizerAccount") private var sizerAccount = ""
    @AppStorage("marketsSizerRiskPct") private var sizerRiskPct = ""
    private var parsedAccount: Double? { StockSageInput.positiveAmount(sizerAccount) }
    /// 0–1 fraction (StockSageInput.percent returns 0–100, matching the card sites' own
    /// `StockSageInput.percent(sizerRiskPct)` then `/ 100`) — pre-divided here since every
    /// non-card call site below wants a bare riskFraction, not a displayable percent.
    private var parsedRiskFraction: Double? { StockSageInput.percent(sizerRiskPct).map { $0 / 100 } }
    /// Focus identity for the three add-holding fields → accent focus glow,
    /// matching the app's other primary inputs.
    // Observe the live task, not an onAppear snapshot that misses launch/foreground changes.
    @ObservedObject private var monitor: StockSageMonitor
    private var monitoring: Bool { monitor.isRunning }
    // Shared key with StockSageMonitor.watchlistOnlyKey — scopes the alert scan to the watchlist.
    @AppStorage("marketsWatchlistOnly") private var watchlistOnly = false
    // User-set price-alert form.
    @State private var paSymbol = ""
    @State private var paTarget = ""
    @State private var paDirection: PriceAlert.Direction = .above
    @State private var paError = ""
    @State private var showPriceAlertFailure = false
    @State private var notificationsDenied = false
    @State private var alertSignals: [StockSageSignal] = []
    @State private var checkingAlerts = false
    @State private var monitorError = ""
    /// True once the user has tapped "Check now" at least once, so the empty-state copy is
    /// honest ("no strong signals found") rather than pre-emptive ("no signals right now").
    @State private var hasScanned = false
    @State private var lastScanExamined = 0
    // Hover states — one per interactive surface type.
    @State private var hoveredSignalID: String?
    @State private var hoveredAlertSymbol: String?
    @State private var hoveredHeatID: UUID?
    @State private var hoveredIdeaID: String?
    @State private var mtfFetchCompleted: Set<String> = []
    /// The symbol the sheet's .task(id:) last ran a refresh chain for. nil means "the sheet
    /// hasn't opened yet this session" (or just closed) — distinguishes first-open from a
    /// prev/next STEP so the rapid-stepping debounce only applies to the step case, never the
    /// dominant plain-open path. Reset to nil in .onChange(of: selectedIdea) when the sheet
    /// closes, so re-opening any idea afterward is treated as a fresh first-open, not a step.
    @State private var lastSheetSymbol: String? = nil
    @Environment(\.scenePhase) private var scenePhase
    @State private var displayDate = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let qaDetailSymbol: String?
    private let chatSession: StockSageChatSession
    private let horizonResearch: StockSageHorizonResearch
    init(chatSession: StockSageChatSession, qaSection: MarketSection = .sameDay, qaDetailSymbol: String? = nil,
         store: StockSageStore = .shared, aiAssessments: StockSageAIAssessments = .shared,
         portfolio: StockSagePortfolio = .shared, journal: StockSageJournalStore = .shared,
         paperStore: StockSagePaperTradeStore = .shared, live: StockSageLiveStream = .shared,
         velocityHistory: StockSageVelocityHistoryStore = .shared, monitor: StockSageMonitor = .shared,
         researchHistory: StockSageResearchHistory = .shared,
         horizonResearch: StockSageHorizonResearch = .shared,
         notificationRouter: StockSageNotificationRouter = .shared) {
        self.chatSession = chatSession
        self.horizonResearch = horizonResearch
        _store = ObservedObject(wrappedValue: store)
        _notificationRouter = ObservedObject(wrappedValue: notificationRouter)
        _aiAssessments = ObservedObject(wrappedValue: aiAssessments)
        _portfolio = ObservedObject(wrappedValue: portfolio)
        _journal = ObservedObject(wrappedValue: journal)
        _paperStore = ObservedObject(wrappedValue: paperStore)
        _live = ObservedObject(wrappedValue: live)
        _velocityHistory = ObservedObject(wrappedValue: velocityHistory)
        _monitor = ObservedObject(wrappedValue: monitor)
        _researchHistory = ObservedObject(wrappedValue: researchHistory)
        let args = ProcessInfo.processInfo.arguments
        let initialSection: MarketSection
        if let i = args.firstIndex(of: "--section"), i + 1 < args.count,
           let s = MarketSection(rawValue: args[i + 1]) {
            initialSection = Self.resolvedSection(s)
        } else {
            initialSection = Self.resolvedSection(qaSection)
        }
        _selectedPrimarySection = State(initialValue: initialSection.primaryDestination)
        _libraryNavigationPath = State(initialValue: initialSection.libraryPath)
        self.qaDetailSymbol = qaDetailSymbol
    }

    var body: some View {
        Group {
            if let sym = qaDetailSymbol {
                if let idea = store.ideas.first(where: { $0.symbol.uppercased() == sym.uppercased() }) {
                    ideaDetailSheet(idea)
                } else {
                    Text("QA: no such idea — \(sym)").foregroundStyle(DS.Palette.dangerSoft)
                }
            } else {
                normalBody
            }
        }
        .modifier(DSReducedMotion())
        .onChange(of: section) { _, current in
            if current != .catalysts { pendingModelSettingsReveal = nil }
        }
        #if os(macOS)
        .background {
            StockSageModelSetupWindowLink(openModelSettings: openModelSettings)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        #endif
    }

    private func erasedOnIOS<V: View>(_ v: V) -> some View {
        #if os(iOS)
        return AnyView(v)
        #else
        return v
        #endif
    }

    @ViewBuilder private var normalBody: some View {
        VStack(spacing: 0) {
            Group {
            #if os(macOS)
            desktopWorkspace
            #else
            phoneWorkspace

            #endif
            }
            .onReceive(store.$priceAlertsPersistenceError) { error in
                if error != nil { showPriceAlertFailure = true }
            }
            .alert("Price alerts need attention", isPresented: $showPriceAlertFailure) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(store.priceAlertsPersistenceError ?? "The alert was not saved. Check Alerts for details.")
            }
            #if os(iOS)
            .refreshable { await store.refresh() }
            #endif
            .task(id: store.lastFullRefreshAt) {
                guard !StockSageStore.isRunningTests else { return }
                await store.refreshCatalysts()
            }
            .onChange(of: massiveCredentialRevision, initial: true) { _, _ in
                guard !StockSageStore.isRunningTests else { return }
                store.restartEarningsSweep()
            }
            .task(id: StockSageMassiveEvents.RefreshKey(symbols: Set(store.trackedSymbolsUnion), refreshedAt: store.lastFullRefreshAt,
                                                     credentialRevision: massiveCredentialRevision)) {
                guard !StockSageStore.isRunningTests, !CommandLine.arguments.contains("--qa") else { return }
                await store.refreshCompanyEvents()
            }
            .task(id: StockSageMassiveSplits.RefreshKey(trades: journal.open, refreshedAt: store.lastFullRefreshAt,
                credentialRevision: massiveCredentialRevision, policyRevision: policyRevision)) {
                guard !StockSageStore.isRunningTests, !CommandLine.arguments.contains("--qa") else { return }
                await store.refreshJournalSplits(journal.open)
            }
            .task(id: personalQuoteRefreshKey) {
                guard !StockSageStore.isRunningTests, !CommandLine.arguments.contains("--qa") else { return }
                await store.refreshMissingTrackedQuotes()
            }
            // One whole-market T.*,Q.* socket. Board changes only select the UI projection.
            .task(id: streamSubscriptionKey) {
                guard !StockSageStore.isRunningTests else { return }
                // The stream tears itself down when policy disallows external access and returns
                // from its publication loop, so re-entering here is the only thing that can bring
                // it back when access is restored.
                guard liveStreamEnabled, ToolPolicy.isExternalAllowed else { live.stop(); return }
                live.start(symbols: store.trackedSymbolsUnion)
            }
            .task(id: autoRefreshEnabled) {
                guard !StockSageStore.isRunningTests, autoRefreshEnabled else { return }
                while !Task.isCancelled {
                    let interval = Self.refreshIntervals(thermal: ProcessInfo.processInfo.thermalState).streamGap
                    try? await Task.sleep(for: .seconds(interval))
                    guard !Task.isCancelled, autoRefreshEnabled else { break }
                    await store.refreshStreamGap()
                }
            }
            .task(id: autoRefreshEnabled) {
                guard !StockSageStore.isRunningTests, autoRefreshEnabled else { return }
                while !Task.isCancelled {
                    let interval = Self.refreshIntervals(thermal: ProcessInfo.processInfo.thermalState).full
                    try? await Task.sleep(for: .seconds(interval))
                    guard !Task.isCancelled, autoRefreshEnabled else { break }
                    await store.refresh()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .stockSageOpenSymbol)) { note in
                guard let symbol = note.object as? String else { return }
                if let idea = store.ideas.first(where: { $0.symbol.caseInsensitiveCompare(symbol) == .orderedSame }) {
                    selectedIdea = idea
                } else {
                    openSection(.alerts)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .stockSageResearchReady)) { _ in
                openSection(.briefing)
            }
            .onChange(of: notificationRouter.pending, initial: true) { _, route in
                guard let route else { return }
                showIOSSettings = false
                showFeedDiagnostics = false
                switch route.destination {
                case .research:
                    selectedIdea = nil
                    openSection(.briefing)
                case .symbol(let symbol):
                    if let idea = store.ideas.first(where: { $0.symbol.caseInsensitiveCompare(symbol) == .orderedSame }) {
                        selectedIdea = idea
                    } else {
                        selectedIdea = nil
                        openSection(.alerts)
                    }
                }
                notificationRouter.acknowledge(route.id)
            }

        }
        // Canvas with atmosphere (macOS 27 overhaul): slate wash + faint crimson
        // aurora — the depth Liquid Glass materials sample. Was flat codeSurface.
        .background(DSCanvasBackground().ignoresSafeArea())
        .onChange(of: store.ideasUpdated) { _, _ in
            guard !StockSageStore.isRunningTests else { return }
            writeWidgetSnapshot()
        }
        .task(id: scenePhase) {
            guard !StockSageStore.isRunningTests, scenePhase == .active else { return }
            // A display clock ages existing quotes even with every feed disabled.
            // It performs no fetch, assessment, or saved-record mutation.
            while !Task.isCancelled {
                displayDate = Date()
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
            }
        }
        .task {
            guard !StockSageStore.isRunningTests, !ProcessInfo.processInfo.arguments.contains("--qa") else { return }
            await store.refresh()

        }
        .modifier(IdeaDetailPresentation(selection: $detailEvidence.selection,
            selectionEpoch: detailEvidence.selectionEpoch, load: loadDetailEvidence) { idea in
            ideaDetailSheet(idea)
                #if os(iOS)
                // Accessibility text needs the full sheet; standard text keeps both detents.
                .presentationDetents(workspaceTypeSize.isAccessibilitySize ? [.large] : [.medium, .large],
                    selection: workspaceTypeSize.isAccessibilitySize ? .constant(.large) : $detailDetent)
                .presentationDragIndicator(.visible)
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationContentInteraction(.scrolls)
                #endif
        })
        // Reset plan-copy feedback when the sheet closes (selectedIdea → nil) OR steps to a
        // DIFFERENT idea via the prev/next chevrons — "Copied" must never describe the
        // previous idea's plan while a new symbol is on screen (honesty floor).
        .onChange(of: selectedIdea) { oldVal, newVal in
            if oldVal?.id != newVal?.id { planCopied = false }
            // Sheet closed: forget the last-refreshed symbol so the NEXT open (any idea) is
            // treated as a fresh first-open by the .task(id:) debounce, not a step.
            if newVal == nil { lastSheetSymbol = nil }
        }
    }

    private static func resolvedSection(_ destination: MarketSection) -> MarketSection {
        destination.resolved(legacyHorizon: StockSageStore.isRunningTests ? .week
            : StockSageResearchModesPanel.Presentation.restore(from: .standard))
    }

    private func openSection(_ destination: MarketSection) {
        let resolved = Self.resolvedSection(destination)
        if resolved != .weekResearch { weekPresentation.selected = nil }
        if resolved != .fortnightResearch { fortnightPresentation.selected = nil }
        if resolved != .catalysts { pendingModelSettingsReveal = nil }
        selectedPrimarySection = resolved.primaryDestination
        libraryNavigationPath = resolved.libraryPath
        if let horizon = resolved.researchHorizon, !StockSageStore.isRunningTests {
            StockSageResearchModesPanel.Presentation.save(horizon, to: .standard)
        }
    }

    private var primarySelection: Binding<MarketSection> {
        Binding(get: { selectedPrimarySection }, set: openSection)
    }

    private func researchPanel(_ horizon: StockSageHorizonResearch.Horizon) -> StockSageResearchModesPanel {
        StockSageResearchModesPanel(store: store, research: horizonResearch,
            presentation: horizon == .week ? $weekPresentation : $fortnightPresentation,
            showHorizon: { openSection(.researchDestination($0)) })
    }

    private var researchActivity: some View {
        StockSageResearchActivityNavigation(destination: section, horizons: horizonResearch, open: openSection)
    }

    private var workspaceNavigation: some View {
        // Let native navigation own its path. Projecting every write through a single
        // section loses stack state and can restore a previously displayed destination.
        NavigationStack(path: $libraryNavigationPath) {
            Group {
                #if os(macOS)
                if selectedPrimarySection == .library {
                    libraryList.navigationTitle("Library")
                } else if section == .sameDay {
                    StockSageSameDayResearchPanel(store: store)
                } else if let horizon = section.researchHorizon {
                    researchPanel(horizon)
                } else {
                    desktopSupportingPage(section)
                }
                #else
                libraryList.navigationTitle("Library")
                #endif
            }
                .navigationDestination(for: MarketSection.self) { destination in
                    #if os(macOS)
                    desktopSupportingPage(destination)
                        .navigationTitle(destination.workspaceTitle)
                        .toolbar { desktopToolbar }
                    #else
                    phonePageBody(destination)
                    #endif
                }
        }
    }

    private var libraryList: some View {
        List {
            Section("Your research and records") {
                libraryLinks(MarketSection.recordSections)
                #if os(macOS)
                StockSageWhatsAppButton().padding(.vertical, 8)
                #endif
            }
            Section("Market context") { libraryLinks(MarketSection.contextSections) }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .safeAreaInset(edge: .top, spacing: 0) { researchActivity }
        #else
        .listStyle(.inset)
        #endif
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("workspace.library")
    }

    private func libraryLinks(_ destinations: [MarketSection]) -> some View {
        ForEach(destinations.filter { $0.primaryDestination == .library }) { destination in
            NavigationLink(value: destination) {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(destination.workspaceTitle).font(.headline)
                        Text(StockSageDesktop.subtitle(for: destination))
                            #if os(macOS)
                            .font(.callout).foregroundStyle(DS.Palette.textSecondary)
                            #else
                            .font(.caption).foregroundStyle(.secondary)
                            #endif
                            .fixedSize(horizontal: false, vertical: true)
                    }.padding(.vertical, 8)
                } icon: {
                    Image(systemName: StockSageDesktop.icon(for: destination))
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(DS.Palette.accentText)
                        .frame(width: 30, height: 30)
                        .background(DS.Palette.surface, in: .rect(cornerRadius: DS.Radius.small))
                }
            }
            #if os(macOS)
            .listRowBackground(DS.Palette.surfaceAlt)
            #endif
            .accessibilityIdentifier("library.open.\(destination.rawValue)")
        }
    }

    private func openModelSettings() {
        catalystModelSettingsExpanded = true
        pendingModelSettingsReveal = UUID()
        openSection(.catalysts)
    }

    #if os(macOS)
    @ToolbarContentBuilder private var desktopToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            liveStreamIndicator
            refreshButton
        }
    }

    /// Stores and service lifecycles remain above the changing destination.
    private var desktopWorkspace: some View {
        let panel = researchPanel(section.researchHorizon ?? .week)
        return NavigationSplitView {
            StockSageDesktopNavigation(selection: primarySelection)
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } detail: {
            HSplitView {
                VStack(alignment: .leading, spacing: 0) {
                    feedBanner.padding(.horizontal, 24).padding(.vertical, 6)
                    researchActivity
                    Divider()
                    // Keep the native stack mounted when switching sidebar destinations.
                    // A newly mounted stack can otherwise initialize over a requested path.
                    workspaceNavigation
                }
                // The window owns the minimum size; changing research content must not enlarge its split pane.
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                // Native split panes avoid the macOS 27 inspector constraint loop and
                // delayed close callback that otherwise clears a newly selected stock.
                if section.researchHorizon != nil && panel.detailPresented.wrappedValue {
                    panel.selectedDetail
                        .frame(minWidth: 300, idealWidth: 360, maxWidth: 450, maxHeight: .infinity)
                }
            }
            .navigationTitle(section.workspaceTitle)
            .navigationSubtitle(StockSageDesktop.subtitle(for: section))
            .toolbar { desktopToolbar }
        }
        .navigationSplitViewStyle(.balanced)
    }

    @ViewBuilder private func desktopSupportingPage(_ destination: MarketSection) -> some View {
        // These pages own their scrolling and padding. A second vertical ScrollView
        // makes their inner viewport unbounded and consumes wheel/keyboard navigation.
        if destination == .chat || destination == .microcap || destination == .largecap || destination == .screener {
            page(for: destination).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    page(for: destination)
                        .padding(24).frame(maxWidth: 1200, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .id("desktop-page-top")
                }
                .task(id: pendingModelSettingsReveal) {
                    guard let request = pendingModelSettingsReveal, destination == .catalysts else { return }
                    defer { if pendingModelSettingsReveal == request { pendingModelSettingsReveal = nil } }
                    await Task.yield()
                    guard !Task.isCancelled, pendingModelSettingsReveal == request, section == .catalysts else { return }
                    proxy.scrollTo("catalysts-model-settings", anchor: .top)
                }
            }
        }
    }
    #endif

    private var desktopHome: some View {
        VStack(alignment: .leading, spacing: 28) {
            #if os(macOS)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom) {
                    desktopHomeHeading
                    Spacer(minLength: 24)
                    MarketSessionClockView().fixedSize()
                }
                VStack(alignment: .leading, spacing: 14) {
                    desktopHomeHeading
                    MarketSessionClockView()
                }
            }
            #else
            desktopHomeHeading
            #endif
            TimelineView(.periodic(from: .now, by: 60)) { context in
                StockSageResearchHomeSummary(store: store, history: researchHistory, now: context.date) { horizon in
                    openSection(horizon == .week ? .weekResearch : .fortnightResearch)
                }
            }
            #if os(macOS)
            let links = AnyLayout(HStackLayout(spacing: 0))
            #else
            let links = AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            #endif
            links {
                desktopHomeLink("Watchlist", detail: "Tracked tickers: \(store.userSymbols.count)", section: .watchlist)
                #if os(macOS)
                Divider().frame(height: 32)
                #else
                Divider()
                #endif
                desktopHomeLink("Rules screener", detail: "Supporting market context", section: .ideas)
                #if os(macOS)
                Divider().frame(height: 32)
                #else
                Divider()
                #endif
                desktopHomeLink("Ask AI", detail: "Your local research chat", section: .chat)
            }
            Divider()
            DisclosureGroup("Market context") {
                VStack(alignment: .leading, spacing: 18) {
                    #if os(iOS)
                    MarketSessionClockView()
                    #endif
                    briefingSection
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 18)], alignment: .leading, spacing: 18) {
                        erasedOnIOS(regimeCard).frame(maxHeight: .infinity, alignment: .top)
                        erasedOnIOS(catalystCard).frame(maxHeight: .infinity, alignment: .top)
                    }
                    forwardProgressStrip
                    DisclosureGroup("Research assumptions and money velocity") { moneyVelocityCard.padding(.top, 12) }
                }.padding(.top, 12)
            }
            .font(.callout)
        }
    }

    private var desktopHomeHeading: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(StockSageResearchHistoryView.sessionDateLabel(Date.now))
                .font(.callout).foregroundStyle(.secondary)
            Text("Saved research").font(.largeTitle.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func desktopHomeLink(_ title: String, detail: String, section target: MarketSection) -> some View {
        Button { openSection(target) } label: {
            HStack(spacing: 12) {
                Image(systemName: StockSageDesktop.icon(for: target))
                    .font(.system(size: 20)).foregroundStyle(.secondary)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel("\(title), \(detail)")
    }

    /// Honest feed status: the live (green) note once real quotes land, otherwise
    /// the sample/offline notice — surfacing `feedError` (web off, unreachable)
    /// when there is one so the message is actionable.
    /// The ONE place a feed banner's sentence is styled, so the line cap cannot be reinstated in
    /// two banners and forgotten in the third. Deliberately not `private`: the regression test
    /// renders THIS, not a copy of it, at a degenerate width.
    /// See the note on `feedBanner` for what an uncapped sentence did to the whole window.
    @ViewBuilder static func bannerSentence(_ text: String, summary: String? = nil) -> some View {
        #if os(iOS)
        DisclosureGroup {
            Text(text).font(.caption).foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        } label: {
            Text(summary ?? text).font(.caption).foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44, alignment: .leading)
        }
        .tint(DS.Palette.textSecondary)
        .accessibilityHint("Expand for the full data source, freshness and feed details")
        #else
        Text(text)
            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.85))
            .fixedSize(horizontal: false, vertical: true)
            .lineLimit(bannerSentenceLineLimit)
        #endif
    }

    /// Three lines covers the longest live-banner sentence down to the 900pt window floor;
    /// the test pins that this stays finite, not that it stays 3.
    static let bannerSentenceLineLimit = 3

    @ViewBuilder private var feedBanner: some View {
        if store.isSampleData { sampleBanner }
        else if store.loadedFromCache { cachedBanner }   // last-good disk cache is NOT live — say so
        else { liveBanner }
    }

    private var feedPolicySuffix: String {
        feedOfflineOnly ? " · Offline Mode" : (!feedWebAccess ? " · Web access off" : "")
    }

    /// Cached (last-good) prices loaded from disk after a failed/unreachable refresh. These are real
    /// numbers but NOT live — showing them under the green "Live" banner would imply a freshness the
    /// data doesn't have, so it gets its own amber banner with the snapshot age.
    private var cachedBanner: some View {
        HStack(spacing: DS.Space.sm) {
            Image(systemName: "clock.arrow.circlepath").font(.system(size: mvFont11))
                .foregroundStyle(DS.Palette.warningSoft)
            Self.bannerSentence(cachedBannerText, summary: "Cached prices · not live" + feedPolicySuffix)
            Spacer()
        }
        .padding(.vertical, 6)
    }

    private var cachedBannerText: String {
        let reason = store.feedError.map { " \($0)" } ?? " Refreshing live quotes…"
        return "Cached prices — NOT live. See each stock’s observation age; saving the cache does not refresh its quotes.\(reason)"
    }

    private var liveBanner: some View {
        let asOf = store.closeableQuoteAsOf ?? store.quoteAsOf
        let now = displayDate
        let stale = Self.freshnessStale(asOf: asOf, now: now)
            || asOf.map { !$0.timeIntervalSince1970.isFinite || $0 > now } == true
        let tint = stale ? DS.Palette.warningSoft : DS.Palette.successSoft
        let text = Self.quoteBannerText(asOf: asOf,
            source: StockSageStore.quoteSourceLabel(store.symbols, asOf: asOf), now: now)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: DS.Space.sm) {
                Circle().fill(tint).frame(width: 7, height: 7)
                    .shadow(color: stale ? .clear : tint.opacity(0.7), radius: 4)
                Self.bannerSentence(text, summary: asOf.flatMap { date in
                    date.timeIntervalSince1970.isFinite && date <= now
                        ? "\(stale ? "Last quote · not live" : "Latest dated quote") · \(date.formatted(date: .abbreviated, time: .shortened)). Other stocks may be older."
                        : nil
                } ?? "Price freshness unverified · no usable timestamp")
                Spacer()
            }
            if let err = store.feedError {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft)
                    Text(err).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(3)
                }
            }
        }
        .padding(.vertical, 6)
    }

    /// Dates ONE accepted observation, not every row on a partially refreshed board.
    static func quoteBannerText(asOf: Date?, source: String, now: Date) -> String {
        guard let asOf else { return "Price age unknown · \(source) — no market timestamp. Educational, not financial advice." }
        guard asOf.timeIntervalSince1970.isFinite, now.timeIntervalSince1970.isFinite, asOf <= now else {
            return "Price timestamp unverified · \(source). Educational, not financial advice."
        }
        let state = Self.freshnessStale(asOf: asOf, now: now) ? "Last observed quote (not live)" : "Latest dated quote"
        return "\(state) · \(source) · \(asOf.formatted(date: .abbreviated, time: .shortened)). "
            + "Other symbols may be older or unavailable. Yahoo fallback may be delayed. Educational, not financial advice."
    }

    // MARK: Market regime gauge

    @ViewBuilder private var regimeSubline: some View {
        if let r = store.regime {
            Text(String(format: "Suggested sizing: ×%.2f of normal", r.sizingBias))
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Risk-on / risk-off gauge — biases how much to size.")
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var regimeCard: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: 10) {
                Image(systemName: store.regime.map { regimeIcon($0.state) } ?? "speedometer")
                    .font(.system(size: mvFont16))
                    .foregroundStyle(store.regime.map { regimeColor($0.state) } ?? DS.Palette.accentText)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.regime?.state.rawValue ?? "Market regime")
                        .font(.system(size: fontCardTitle, weight: .semibold)).foregroundStyle(.white)
                        .help(StockSageGlossary.regimeHelp)
                    // iPhone renders this below the row at full width (see after the HStack).
                    #if !os(iOS)
                    regimeSubline
                    #endif
                }
                Spacer()
                Button { Task { await store.refreshRegime() } } label: {
                    HStack(spacing: 6) {
                        Group {
                            if store.isLoadingRegime { ProgressView().controlSize(.small).tint(.white) }
                            else { Image(systemName: "speedometer").font(.system(size: mvFont11, weight: .semibold)) }
                        }
                        Text(store.isLoadingRegime ? "Gauging…" : (store.regime == nil ? "Gauge" : "Refresh"))
                            .font(.system(size: mvFont11, weight: .semibold)).contentTransition(.opacity)
                    }
                    .foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 5)
                    .background(DS.Palette.accent, in: Capsule())
                }
                .buttonStyle(LuxPressStyle()).disabled(store.isLoadingRegime)
                .help("Gauge the market regime (S&P 500 trend, momentum/RSI, breadth, VIX)")
            }
            // iPhone: sub-line at FULL card width, below the title/CTA row.
            #if os(iOS)
            regimeSubline
            #endif
            if let r = store.regime {
                convictionMeter((r.riskScore + 1) / 2, color: regimeColor(r.state))   // −1…+1 → 0…1
                    .accessibilityLabel("Risk gauge")
                    .accessibilityValue(String(format: "%@ %.0f percent", r.riskScore >= 0 ? "risk-on" : "risk-off", abs(r.riskScore) * 100))
                ForEach(Array(r.signals.prefix(4).enumerated()), id: \.offset) { _, s in
                    Text("· \(s)").font(.caption2).foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(r.caveat).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text(store.regimeEvidenceText).font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let at = store.regimeGaugedAt {
                    Text(store.regimeIsStale
                         ? "⚠︎ Gauged \(at.formatted(.relative(presentation: .named))) — stale, re-gauge."
                         : "Gauged \(at.formatted(.relative(presentation: .named))).")
                        .font(.system(size: mvFont9)).foregroundStyle(store.regimeIsStale ? DS.Palette.warningSoft : DS.Palette.textSecondary)
                }
            }
            if let e = store.regimeError {
                Text(e).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .fill(DS.Bezel.cardFill)
                .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(store.regime.map { regimeColor($0.state).opacity(0.35) } ?? DS.Palette.surfaceStroke, lineWidth: 1))
        .animation(DS.Motion.smooth, value: store.regime)
    }

    private func regimeColor(_ s: MarketRegime.State) -> Color {
        switch s {
        case .trendingBull:          return DS.Palette.successSoft
        case .ranging:               return DS.Palette.warningSoft
        case .trendingBear, .crisis: return DS.Palette.danger
        }
    }
    private func regimeIcon(_ s: MarketRegime.State) -> String {
        switch s {
        case .trendingBull: return "arrow.up.right.circle.fill"
        case .ranging:      return "arrow.left.and.right.circle.fill"
        case .trendingBear: return "arrow.down.right.circle.fill"
        case .crisis:       return "exclamationmark.triangle.fill"
        }
    }

    /// True when the Deploy-capital plan carries NO regime disclosure and should — i.e. the
    /// allocator's regime step (`regime.map { adjustedWeight } ?? suggestedFraction`) silently
    /// skipped the risk-off/on brake because the regime was never gauged, or the gauge is old
    /// enough to be untrustworthy. Pure/testable: nil regime OR stale regime → true; a fresh,
    /// present regime → false (the allocator's own caveat already discloses that case).
    static func regimeWarningNeeded(regime: MarketRegime?, isStale: Bool) -> Bool {
        regime == nil || isStale
    }

    nonisolated static func emptyPlanSentence(fundableCandidateCount: Int, truncatedForHeat: Int,
                                              maxHeat: Double, account: Double) -> String {
        let sized = Swift.max(0, fundableCandidateCount - truncatedForHeat)
        var s = "Deploy capital — all \(sized) sized position\(sized == 1 ? "" : "s") \(sized == 1 ? "is" : "are") below the 1-share minimum at this $\(String(format: "%.0f", account)) account size."
        if truncatedForHeat > 0 {
            s += " A further \(truncatedForHeat) qualified idea\(truncatedForHeat == 1 ? " was" : "s were") cut by the \(String(format: "%.0f%%", maxHeat * 100)) heat cap before sizing."
        }
        s += " Raise the account size or pick fewer/cheaper names to see an allocation plan."
        return s
    }

    static func firstScanProgressCaption(isLoadingIdeas: Bool, ideasUpdated: Date?, progress: (current: Int, total: Int)?) -> String? {
        guard isLoadingIdeas, ideasUpdated == nil, let p = progress, p.total > 0 else { return nil }
        return "First scan in progress — \(p.current) of \(p.total) names analyzed; best-so-far, order may change."
    }

    static func ideasTier2NoteCount(isLoadingIdeas: Bool, progress: (current: Int, total: Int)?,
                                     universeCount: Int, isEVSort: Bool, turnOfMonthEnabled: Bool,
                                     hasSeasonality: Bool) -> Int {
        var n = 2
        if isLoadingIdeas, let p = progress, p.total >= universeCount { n += 1 }
        if isEVSort && turnOfMonthEnabled && hasSeasonality { n += 1 }
        return n
    }

    static func deployEffectiveBets(positions: [AllocatedPosition], ideas: [StockSageIdea]) -> EffectiveBets? {
        let sparkBy: [String: [Double]] = Dictionary(ideas.map { ($0.symbol, $0.spark) }, uniquingKeysWith: { a, _ in a })
        let symbols: [String] = positions.map(\.symbol)
        let returns: [[Double]] = symbols.map { StockSagePortfolioAnalytics.dailyReturns(sparkBy[$0] ?? []) }
        return StockSageCorrelationCluster.effectiveBets(symbols: symbols, returns: returns)
    }

    /// One-line caption for the effective-bets diagnostic (pinned by test — copy-plan and the
    /// on-screen caption both call this on the SAME computed `EffectiveBets`, so they can't drift).
    static func effectiveBetsCaption(_ eb: EffectiveBets) -> String {
        String(format: "Effective bets ≈ %.1f of %d — correlated positions count less", eb.nEff, eb.n)
    }


    nonisolated static func updatedAgoLabel(since when: Date, now: Date) -> String {
        let secs = max(0, Int(now.timeIntervalSince(when)))
        if secs < 60 { return "updated \(secs)s ago" }
        return "updated \(secs / 60)m ago"
    }

    @ViewBuilder private var liveStreamIndicator: some View {
        let diagnostics = live.diagnosticText
        if liveStreamEnabled {
            Button { showFeedDiagnostics.toggle() } label: {
            HStack(spacing: 4) {
                Circle().fill(live.isStreaming ? DS.Palette.successSoft : .orange).frame(width: 6, height: 6)
                Text(live.isStreaming ? "LIVE · US" : live.connectionLabel)
                    .font(.system(size: mvFont9, weight: .bold))
                if live.gapCount > 0 { Text("Gaps: \(live.gapCount)").font(.system(size: mvFont9)) }
            }
            }
            .buttonStyle(.plain)
            .foregroundStyle(live.isStreaming ? DS.Palette.successSoft : .orange)
            // Bound once: `diagnosticText` is six String(format:) calls plus a dozen
            // concatenations, and two modifiers reading it evaluated it twice per render.
            .accessibilityLabel(diagnostics)
            .help(diagnostics)
            #if os(macOS)
            // One toolbar item, one instance total — a popover here is fine. On iPhone this
            // view is instantiated per loaded tab (up to 11) sharing one `showFeedDiagnostics`;
            // presenting from whichever instance is offscreen risks a UIKit "not in the window
            // hierarchy" presentation, so that platform hoists a single sheet onto the TabView
            // root instead (see phoneWorkspace) and this button only toggles the flag.
            .popover(isPresented: $showFeedDiagnostics) {
                Text(diagnostics).font(.caption).padding().frame(maxWidth: 440)
            }
            #endif
        }
    }

    /// System-chrome toolbar item (SWIFT_PITFALLS #5/#8): the hand-drawn circle belonged to the
    /// retired custom header; inside a system toolbar the platform draws the control.
    private var refreshButton: some View {
        Button("Refresh live quotes", systemImage: "arrow.clockwise") { Task { await store.refresh() } }
            .disabled(store.isRefreshing)
            .help("Refresh live quotes")
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()

    private var sampleBanner: some View {
        HStack(spacing: DS.Space.sm) {
            Image(systemName: "info.circle.fill").foregroundStyle(DS.Palette.warningSoft)
            // D5 (rotation-3 triage): `feedError ?? sample` hid the sample-data truth whenever a
            // feed error was ALSO present — both facts are true simultaneously (on sample data
            // AND the live feed errored) and the reader needs both, not whichever one won ??.
            Self.bannerSentence("Sample data — illustrative prices, not live quotes."
                 + (store.feedError.map { " \($0)" } ?? " Waiting for the Tadawul + NASDAQ feed."),
                 summary: "Sample prices · not live" + (feedPolicySuffix.isEmpty
                    ? (store.feedError == nil ? " · waiting for the feed" : " · feed unavailable") : feedPolicySuffix))
            Spacer()
        }
        .padding(.vertical, 6)
    }

    #if os(iOS)
    /// Builds its content only while on screen (plus an opt-in keep-alive), so hidden tabs cost
    /// nothing per store tick. Appearance is tracked by a zero-size sentinel, which fires whether the
    /// tab is a bar item or a route pushed from the system More list.
    private struct PhonePage<Content: View>: View {
        let keepAlive: Bool
        @ViewBuilder let content: () -> Content
        @State private var visible = false
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: 0)
                    .onAppear { visible = true }
                    .onDisappear { visible = false }
                if visible || keepAlive { content() }
            }
        }
    }

    /// One tab's content: the feed banner, the visibility-gated page, and Home's extra context
    /// cards. Not itself a navigation container — see `phoneWorkspace` for why.
    private func phonePageBody(_ destination: MarketSection) -> some View {
        Group {
            if destination == .chat {
                VStack(spacing: 0) {
                    researchActivity
                    PhonePage(keepAlive: true) { erasedOnIOS(page(for: .chat)) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if destination == .sameDay {
                VStack(alignment: .leading, spacing: 0) {
                    erasedOnIOS(feedBanner).padding(.horizontal, 16)
                    researchActivity
                    StockSageSameDayResearchPanel(store: store)
                }
            } else {
                ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        erasedOnIOS(feedBanner)
                        researchActivity
                        PhonePage(keepAlive: false) {
                            VStack(alignment: .leading, spacing: 22) {
                                erasedOnIOS(page(for: destination))
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: 780, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .task(id: pendingModelSettingsReveal) {
                    guard let request = pendingModelSettingsReveal, destination == .catalysts else { return }
                    defer { if pendingModelSettingsReveal == request { pendingModelSettingsReveal = nil } }
                    await Task.yield()
                    guard !Task.isCancelled, pendingModelSettingsReveal == request, section == .catalysts else { return }
                    proxy.scrollTo("catalysts-model-settings", anchor: .top)
                }
                }
            }
        }
        .background(DSCanvasBackground().ignoresSafeArea())
        .toolbarBackground(DS.Palette.bgTop, for: .navigationBar, .tabBar)
        .navigationTitle(destination.workspaceTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                liveStreamIndicator
                refreshButton
                Button("Settings", systemImage: "gearshape") { showIOSSettings = true }
            }
        }
    }

    /// Four native destinations; supporting pages use Library's ordinary back navigation.
    private var phoneWorkspace: some View {
        TabView(selection: primarySelection) {
            ForEach(MarketSection.phoneSections) { destination in
                Tab(value: destination) {
                    if destination == .library {
                        workspaceNavigation
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button("Settings", systemImage: "gearshape") { showIOSSettings = true }
                                }
                            }
                    } else {
                        NavigationStack { phonePageBody(destination) }
                    }
                } label: {
                    Label(destination.tabTitle, systemImage: StockSageDesktop.icon(for: destination))
                        .accessibilityLabel(destination.workspaceTitle)
                }
            }
        }
        .tint(DS.Palette.accent)
        .sheet(isPresented: $showIOSSettings) {
            StockSageIOSSettingsSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showFeedDiagnostics) {
            NavigationStack {
                ScrollView {
                    Text(live.diagnosticText).font(.body).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding()
                }
                .navigationTitle("Feed diagnostics")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showFeedDiagnostics = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
    #endif


    @ViewBuilder private func page(for destination: MarketSection) -> some View {
        switch destination {
        case .watchlist:
            #if os(macOS)
            VStack(alignment: .leading, spacing: 24) {
                signalListView(watchlistOnly: true)
                StockSageAnalystFeedView(store: store)
            }
            #else
            signalListView(watchlistOnly: true)
            #endif
        case .all:       signalListView(watchlistOnly: false)
        case .ideas:           ideasSection
        case .catalysts:       catalystsSection
        case .heatmap:         heatmap
        case .portfolio:       portfolioSection
        case .alerts:          alertsSection
        case .briefing:        desktopHome
        case .research:        researchPanel(Self.resolvedSection(.research).researchHorizon ?? .week)
        case .sameDay:         StockSageSameDayResearchPanel(store: store)
        case .microcap:        StockSageSameDayResearchPanel(store: store, research: .microcap)
        case .largecap:        StockSageSameDayResearchPanel(store: store, research: .largecap)
        case .screener:
            #if os(macOS)
            StockSageStockScreenerView(store: store)
            #else
            Text("The stock screener is available on your Mac.")
            #endif
        case .weekResearch:    researchPanel(.week)
        case .fortnightResearch: researchPanel(.fortnight)
        case .library:         libraryList
        case .paper:
            #if os(macOS)
            StockSagePaperAutomationPanel()
            #else
            ContentUnavailableView {
                Label("Legacy paper history stays on your Mac", systemImage: "desktopcomputer")
            } description: {
                Text("Open the Mac app to inspect its retained legacy account and history. New same-day runs are disabled, and open positions are not monitored after relaunch. This iPhone does not sync that legacy account. Open Same-day pick for manual intraday research, or either trading-day Top 5 tab.")
            }
            #endif
        case .chat:
            #if os(macOS)
            StockSageChatSection(store: store, openModelSettings: openModelSettings, chat: chatSession)
            #else
            StockSageChatSection(store: store, openModelSettings: openModelSettings,
                                chat: chatSession, feedNotice: AnyView(feedBanner))
            #endif
        }
    }

    // MARK: Alerts

    private var alertsSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                Toggle(isOn: Binding(get: { monitoring }, set: { toggleMonitoring($0) })) {
                    Label("Price-alert monitoring", systemImage: "bell.badge.fill")
                        .font(.headline)
                }
                .tint(DS.Palette.accent)
                .accessibilityLabel("Price-alert monitoring")
                .sensoryFeedback(.selection, trigger: monitoring)
                Text("This control checks only your saved price levels. Enable automatic Astra assessments separately in Micro cap or Large cap. Gemma research and outcome reviews remain manual.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Divider().padding(.vertical, 4)
                Toggle("Check only my watchlist", isOn: $watchlistOnly)
                    .font(.body).tint(DS.Palette.accent)
                    .disabled(store.userSymbols.isEmpty)
                Text(watchlistOnly && !store.userSymbols.isEmpty
                    ? "Check now scans only your \(store.userSymbols.count) watchlist name\(store.userSymbols.count == 1 ? "" : "s"). This filter does not change saved price alerts."
                    : "Check now scans the tracked market board. Turn on the watchlist filter to narrow this manual rules check. Saved price alerts are unchanged.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !monitorError.isEmpty {
                    Text(monitorError).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                        .transition(.opacity.combined(with: .offset(y: -4)))
                }
                Button { Task { await checkAlertsNow() } } label: {
                    HStack(spacing: 6) {
                        Group {
                            if checkingAlerts { ProgressView().controlSize(.small).tint(DS.Palette.accent) }
                            else { Image(systemName: "arrow.clockwise").font(.system(size: mvFont11, weight: .semibold)) }
                        }
                        .transition(.opacity)
                        .animation(DS.Motion.smooth, value: checkingAlerts)
                        Text(checkingAlerts ? "Checking…" : "Check now")
                            .font(.callout.weight(.medium))
                            .contentTransition(.opacity)
                            .animation(DS.Motion.smooth, value: checkingAlerts)
                    }
                    #if os(iOS)
                    .frame(minHeight: 32)
                    #endif
                }
                .buttonStyle(.bordered).controlSize(.large).disabled(checkingAlerts)
            }
            .animation(DS.Motion.smooth, value: monitorError.isEmpty)
            .padding(DS.Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .fill(DS.Bezel.cardFill)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            )
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .stroke(DS.Palette.surfaceStroke, lineWidth: 1))

            if alertSignals.isEmpty {
                Text(hasScanned
                     ? (lastScanExamined == 0
                        ? "Couldn't scan — no quotes were available (offline or feed error), so nothing was evaluated. Tap Check now to retry."
                        : "No strong signals across \(lastScanExamined) scanned name\(lastScanExamined == 1 ? "" : "s") — mostly Hold. Tap Check now to scan again.")
                     : "Not scanned yet — tap Check now to find strong signals.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .transition(.opacity)
            } else {
                VStack(spacing: 1) {
                    ForEach(alertSignals, id: \.symbol) {
                        signalAlertRow($0)
                            .transition(.opacity.combined(with: .move(edge: .leading)))
                    }
                }
                .animation(DS.Motion.smooth, value: alertSignals.count)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                        .fill(DS.Bezel.cardFill)
                        .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
                )
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                .transition(.opacity)
            }

            priceAlertsPanel
        }
        .animation(DS.Motion.smooth, value: alertSignals.isEmpty)
        .task(id: scenePhase) {
            guard !StockSageStore.isRunningTests, scenePhase == .active else { return }
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            guard !Task.isCancelled else { return }
            notificationsDenied = settings.authorizationStatus == .denied
        }
    }

    // MARK: Price alerts (user-set levels)

    private var priceAlertsPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "target").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Price alerts").font(.system(size: mvFont14, weight: .semibold)).foregroundStyle(.white)
                    Text("Notify me once when a symbol reaches a level I set — at or through it (needs alerts on).")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            if notificationsDenied {
                Text("⚠ Notifications are blocked for StockSage in System Settings → Notifications — price alerts can't reach you. Alerts stay armed (nothing is consumed) and deliver once permission is restored.")
                    .font(.caption).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !monitoring && store.priceAlerts.contains(where: \.isArmed) {
                Text("⚠ Monitoring is off — armed price alerts aren't being checked. Turn on Price-alert monitoring above to activate them.")
                    .font(.caption).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 6) { priceAlertFormFields }
                VStack(alignment: .leading, spacing: 6) { priceAlertFormFields }
            }
            if !paError.isEmpty {
                Text(paError).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                    .transition(.opacity)
            }
            if let error = store.priceAlertsPersistenceError {
                Text(error).font(.caption).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !store.priceAlerts.isEmpty {
                VStack(spacing: 1) {
                    ForEach(store.priceAlerts) { priceAlertRow($0) }
                }
                .animation(DS.Motion.smooth, value: store.priceAlerts.count)
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .fill(DS.Bezel.cardFill)
                .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    @ViewBuilder private var priceAlertFormFields: some View {
        journalField("Ticker", text: $paSymbol, width: 78)
        #if os(iOS)
        Picker("Alert direction", selection: $paDirection) {
            Text("≥").tag(PriceAlert.Direction.above)
            Text("≤").tag(PriceAlert.Direction.below)
        }
        .pickerStyle(.menu).labelsHidden()
        .font(.subheadline.weight(.semibold))
        .fixedSize(horizontal: true, vertical: false)
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel("Alert direction")
        .accessibilityValue(paDirection == .above ? "At or above" : "At or below")
        #else
        DSSegmentPicker(cases: [PriceAlert.Direction.above, .below],
                        selection: $paDirection) { $0 == .above ? "≥" : "≤" }
            .fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: 74, alignment: .leading)
            .accessibilityLabel("Alert direction")
        #endif
        journalField("Price", text: $paTarget, width: 78, numeric: true)
        Button { addPriceAlert() } label: {
            Text("Add").font(.system(size: mvFont11_5, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 11).padding(.vertical, 6)
                #if os(iOS)
                .frame(minHeight: 44)
                #endif
                .background(DS.Palette.accent, in: Capsule())
        }.buttonStyle(LuxPressStyle())
    }

    private func priceAlertRow(_ a: PriceAlert) -> some View {
        let onBoard = store.isOnBoard(a.symbol)
        let noQuote = !store.isSampleData && !store.loadedFromCache && onBoard && currentPrice(a.symbol) == nil
        return HStack(spacing: 10) {
            Text(a.symbol).font(.system(size: mvFont13, weight: .bold, design: .rounded)).foregroundStyle(.white)
            // ALERT-FMT-1 (round-3 honesty hunt): was bare `.formatted()`, diverging from the
            // shared adaptive formatter every other card/board/sheet uses — this row now matches.
            Text("\(a.direction.symbol) \(adaptivePrice(a.target))").font(.caption).foregroundStyle(.secondary)
            Spacer()
            if a.triggeredAt != nil {
                Text("triggered").font(.caption2.weight(.semibold)).foregroundStyle(DS.Palette.warningSoft)
                Button { store.resetPriceAlert(a.id) } label: {
                    Text("Re-arm").font(.caption2.weight(.semibold)).foregroundStyle(DS.Palette.accentText)
                }.buttonStyle(.plain).touchHitArea().help("Re-arm this alert")
            } else if noQuote {
                // The monitor fetches quotes to check alerts; if this symbol returns nothing,
                // the alert will never fire — show "no quote" rather than a false green "armed".
                Text("no quote")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(DS.Palette.warningSoft)
                    .help("No live price found for \(a.symbol) — alert cannot fire until a quote is available. Check the ticker spelling.")
            } else {
                Text("armed").font(.caption2.weight(.semibold)).foregroundStyle(.green.opacity(0.85))
                    .help(onBoard
                          ? "Armed — checked every cycle while Price-alert monitoring is ON (the manual Check now does not evaluate price alerts)."
                          : "Armed — \(a.symbol) isn't on the board, so its spelling can't be verified here. A valid ticker is still checked every monitoring cycle; a misspelled one can never fire.")
            }
            Button { store.removePriceAlert(a.id) } label: {
                Image(systemName: "trash").font(.system(size: mvFont11)).foregroundStyle(.secondary)
            }.buttonStyle(.plain).touchHitArea().help("Remove alert")
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
    }

    private func addPriceAlert() {
        let sym = paSymbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !sym.isEmpty, !sym.contains(" "), sym.count <= 20 else { paError = "Enter a valid ticker."; return }
        let (price, err) = StockSagePriceAlertEngine.validateTarget(paTarget)
        guard let p = price else { paError = err ?? "Enter a price."; return }
        // Detect a duplicate BEFORE calling the engine so the field contents are preserved and
        // the user gets an honest error instead of a silent success (the engine guard returns
        // without adding, but the view would clear the fields and show no feedback).
        if store.priceAlerts.contains(where: { $0.isArmed && $0.symbol == sym && $0.target == p && $0.direction == paDirection }) {
            paError = "Already armed — this alert is already active."
            return
        }
        if let px = currentPrice(sym), paDirection == .above ? px >= p : px <= p {
            paError = "Already met — \(sym) is \(adaptivePrice(px)) now, so this would fire instantly and disarm. Pick a level the price hasn't crossed."
            return
        }
        guard store.addPriceAlert(symbol: sym, target: p, direction: paDirection) else {
            paError = store.priceAlertsPersistenceError ?? "Already armed — this alert is already active."
            return
        }
        paSymbol = ""; paTarget = ""; paError = ""
    }

    private func signalAlertRow(_ s: StockSageSignal) -> some View {
        let hovered = hoveredAlertSymbol == s.symbol
        return HStack(spacing: 10) {
            Text(s.symbol).font(.system(size: mvFont14, weight: .bold, design: .rounded)).foregroundStyle(.white)
            Text(s.reason).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(s.reason)
            Spacer(minLength: 8)
            Text("Rules: " + s.recommendation.rawValue)
                .font(.system(size: mvFont11, weight: .bold)).foregroundStyle(recTextColor(s.recommendation))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(recColor(s.recommendation), in: Capsule())
        }
        .padding(.horizontal, DS.Space.sm).padding(.vertical, 10)
        .background(hovered ? DS.Palette.accent.opacity(0.06) : Color.clear)
        .contentShape(Rectangle())
        .onHover { over in
            withAnimation(DS.Motion.smooth) {
                if over { hoveredAlertSymbol = s.symbol }
                else if hoveredAlertSymbol == s.symbol { hoveredAlertSymbol = nil }
            }
        }
    }

    private func toggleMonitoring(_ on: Bool) {
        monitorError = ""
        #if os(iOS)
        monitor.foregroundMonitoringEnabled = on
        #endif
        if on {
            do {
                try monitor.start()
            } catch StockSageMonitor.MonitorError.alreadyRunning {
                // Already live: the observed state correctly keeps the toggle on.
            } catch {
                monitorError = error.localizedDescription
            }
        } else {
            monitor.stop()
        }
    }

    private func checkAlertsNow() async {
        checkingAlerts = true
        if watchlistOnly && !store.userSymbols.isEmpty {
            let result = await StockSageMonitor.shared.runWatchlistCycle(store.userSymbols, notify: false)
            alertSignals = result.signals
            lastScanExamined = result.examined
        } else {
            await store.refresh()
            let result = await StockSageMonitor.shared.runCycle(notify: false)
            alertSignals = result.signals
            lastScanExamined = result.examined
        }
        hasScanned = true
        checkingAlerts = false
    }

    // MARK: Portfolio

    private func currentPrice(_ symbol: String) -> Double? {
        Self.portfolioMarkPrice(store.latestQuote(symbol), isSampleData: store.isSampleData, now: displayDate)
    }

    static func portfolioMarkPrice(_ quote: StockSageQuote?, isSampleData: Bool, now: Date) -> Double? {
        quote?.usableHoldingPrice(isSampleData: isSampleData, now: now)
    }

    /// THE one true holding value: per-share price × shares, with the symbol's quote unit applied.
    /// London .L trades in PENCE, so a raw price×shares is ~100× the real (£) value — every value /
    /// P&L site MUST route through here (previously only the currency-exposure widget did, so the
    /// headline total, position rows, rebalance and allocation all over-valued .L holdings ~100×).
    private func holdingValue(_ symbol: String, perShare: Double, shares: Double) -> Double {
        StockSageCurrency.majorUnitValue(symbol: symbol, rawValue: perShare * shares)
    }

    /// ALERT-FMT-1: thin alias onto the single shared formatter (`StockSageCurrency.adaptivePrice`,
    /// pure, tested there) — keeps call sites below unchanged in shape.
    private func adaptivePrice(_ v: Double) -> String { StockSageCurrency.adaptivePrice(v) }

    /// L10N-01: thin alias onto StockSageCurrency.approxAmount (pure, tested there) — keeps
    /// call sites below unchanged in shape.
    private func approxAmount(_ v: Double, symbol: String) -> String {
        StockSageCurrency.approxAmount(v, symbol: symbol)
    }

    /// Same dated resolver for valuations and sizing. Only labelled valuation permits an
    /// old/undated fallback; new sizing must pass forSizing:true. Missing FX is never 1:1.
    private func fxRateToUSD(_ ccy: String, forSizing: Bool = false) -> Double? {
        store.fxConversionToUSD(ccy, forSizing: forSizing)?.rate
    }

    /// CCY→USD rates for every currency held (via `fxRateToUSD`; USD = 1). Currencies with no
    /// rate keep the honest degradation (excluded from USD totals via `untrackedFXCurrencies`).
    private var fxRatesToUSD: [String: Double] {
        var rates: [String: Double] = ["USD": 1]
        for ccy in Set(portfolio.positions.map { conversionCurrencyForSymbol($0.symbol) }) where ccy != "USD" {
            if let r = fxRateToUSD(ccy) { rates[ccy] = r }
        }
        return rates
    }

    private func portfolioHeatLegs(_ trades: [TradeRecord])
        -> [(shares: Double, entry: Double, stop: Double)] {
        trades.compactMap { t -> (shares: Double, entry: Double, stop: Double)? in
            let ccy = conversionCurrencyForSymbol(t.symbol)
            guard let rate = fxRateToUSD(ccy) else { return nil }   // no rate — exclude, never 1:1
            let e = StockSageCurrency.majorUnitValue(symbol: t.symbol, rawValue: t.entry) * rate
            let s = StockSageCurrency.majorUnitValue(symbol: t.symbol, rawValue: t.stop) * rate
            return (shares: t.shares, entry: e, stop: s)
        }
    }

    private func conversionCurrencyForSymbol(_ symbol: String, base: String = "USD") -> String {
        StockSageCurrency.conversionCurrencyForSymbol(symbol, base: base)
    }

    private func usdAmount(_ raw: Double, symbol: String) -> Double? {
        let ccy = conversionCurrencyForSymbol(symbol)
        if ccy == "USD" { return raw }
        guard let rate = fxRateToUSD(ccy) else { return nil }
        return StockSageCurrency.majorUnitValue(symbol: symbol, rawValue: raw) * rate
    }

    private func realizedProfitText(_ s: JournalStats) -> String {
        guard let currency = s.profitCurrency else { return "mixed" }
        return StockSageCurrency.signedAmount(s.totalProfit, currency: currency)
    }

    private func pctOfAccountUSD(_ ps: PositionSize, symbol: String, account: Double) -> Double {
        guard account > 0 else { return ps.pctOfAccount }
        guard let notionalUSD = usdAmount(ps.notional, symbol: symbol) else { return ps.pctOfAccount }
        return notionalUSD / account * 100
    }

    private func sizedPosition(account: Double, riskFraction: Double, symbol: String,
                               entry: Double, stop: Double) -> PositionSize? {
        StockSagePositionSizer.size(account: account, riskFraction: riskFraction, entry: entry, stop: stop,
                                    symbol: symbol, fxRatesToUSD: sizingFXRates(for: [symbol]))
    }

    private func sizingFXRates(for symbols: [String]) -> [String: Double] {
        var rates: [String: Double] = [:]
        for ccy in Set(symbols.map { conversionCurrencyForSymbol($0) }) where ccy != "USD" {
            if let r = fxRateToUSD(ccy, forSizing: true) { rates[ccy] = r }
        }
        return rates
    }

    private var portfolioSection: some View {
        PortfolioPageContent(selection: $desktopPortfolioPage) { page in
            portfolioPage(page)
        }
    }

    /// NavigationStack retains its destination builder. Observe the live page binding in
    /// this child so the picker and rendered content cannot read different parent snapshots.
    /// MarketsView still owns the selection and unfinished holding draft across navigation.
    private struct PortfolioPageContent<Content: View>: View {
        @Binding var selection: StockSageDesktop.PortfolioPage
        @ViewBuilder let content: (StockSageDesktop.PortfolioPage) -> Content

        var body: some View { content(selection) }
    }

    private func portfolioPage(_ page: StockSageDesktop.PortfolioPage) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            #if os(macOS)
            portfolioPicker.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 510)
                .accessibilityIdentifier("desktop.portfolio.tabs")
            #else
            let pickerLayout = workspaceTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            pickerLayout {
                Text("Portfolio view").font(.callout).foregroundStyle(.secondary)
                if !workspaceTypeSize.isAccessibilitySize { Spacer(minLength: 12) }
                portfolioPicker.pickerStyle(.menu).controlSize(.large)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.portfolio.tabs")
            }
            Divider()
            #endif
            switch page {
            case .holdings:
                StockSagePortfolioHoldingsView(store: store, portfolio: portfolio, draft: holdingEntry)
            case .journal: tradeJournalPanel
            case .paper: forwardScoreboardPanel
            case .analytics:
                if !portfolio.hasLoadedRecords {
                    Text(portfolio.lastError ?? "Portfolio unavailable; saved holdings could not be verified.")
                        .font(.callout).foregroundStyle(DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !portfolio.positions.isEmpty {
                    allocationPanel
                    riskParityPanel
                    portfolioAnalyticsPanel
                }
                if portfolio.hasLoadedRecords { correlationHeatmapPanel }
                kellySizerPanel
            }
        }
    }

    private var portfolioPicker: some View {
        Picker("Portfolio view", selection: $desktopPortfolioPage) {
            ForEach(StockSageDesktop.PortfolioPage.allCases) { page in Text(page.title).tag(page) }
        }
    }

    private func numString(_ d: Double) -> String {
        d == d.rounded() ? String(format: "%.0f", d) : String(format: "%.2f", d)
    }

    // MARK: Risk parity

    private var riskParityPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "scalemass.fill").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Risk-parity weights").font(DS.Typography.titleM).foregroundStyle(.white)
                    Text("Size each holding by 1 ÷ volatility so they contribute equal risk.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button { Task { await store.refreshRiskParity() } } label: {
                    HStack(spacing: 6) {
                        Group {
                            if store.isComputingParity { ProgressView().controlSize(.small).tint(.white) }
                            else { Image(systemName: "scalemass").font(.system(size: mvFont11, weight: .semibold)) }
                        }
                        Text(store.isComputingParity ? "Sizing…" : "Balance by risk")
                            .font(.system(size: mvFont11_5, weight: .semibold)).contentTransition(.opacity)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(DS.Palette.accent, in: Capsule())
                }
                .buttonStyle(LuxPressStyle()).disabled(store.isComputingParity)
            }
            if let err = store.parityError {
                Text(err).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
            }
            if !store.riskParityDropped.isEmpty {
                Text("⚠︎ \(store.riskParityDropped.joined(separator: ", ")) excluded — no usable vol data; risk-parity covers only what was assessable.")
                    .font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
            }
            if !store.riskParity.isEmpty {
                // Aggregate multi-lot books: the engine emits one RiskParityTarget per lot; same-symbol
                // lots have identical IDs (symbol), causing undefined SwiftUI ForEach behavior, and
                // the targets are additive (each lot's targetWeight is its share of the whole book's
                // risk budget). Sum currentWeight/targetWeight and average volatility per symbol.
                let aggregatedParity: [RiskParityTarget] = {
                    var bySymbol: [String: RiskParityTarget] = [:]
                    var lotCount: [String: Int] = [:]
                    for t in store.riskParity {
                        if let existing = bySymbol[t.symbol] {
                            bySymbol[t.symbol] = RiskParityTarget(
                                symbol: t.symbol,
                                currentWeight: existing.currentWeight + t.currentWeight,
                                targetWeight: existing.targetWeight + t.targetWeight,
                                volatility: existing.volatility + t.volatility
                            )
                            lotCount[t.symbol, default: 1] += 1
                        } else {
                            bySymbol[t.symbol] = t
                            lotCount[t.symbol] = 1
                        }
                    }
                    // Average volatility across lots; preserve original ordering (first appearance wins).
                    var seen = Set<String>()
                    return store.riskParity.compactMap { t -> RiskParityTarget? in
                        guard seen.insert(t.symbol).inserted, let agg = bySymbol[t.symbol] else { return nil }
                        let n = Double(lotCount[t.symbol] ?? 1)
                        return RiskParityTarget(symbol: agg.symbol, currentWeight: agg.currentWeight,
                                               targetWeight: agg.targetWeight, volatility: agg.volatility / n)
                    }
                }()
                VStack(spacing: 1) { ForEach(aggregatedParity) { parityRow($0) } }
                if let vs = StockSageRiskParity.vsEqualWeight(store.riskParity) {
                    Text(vs.note).font(.caption2).foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Equalizes risk, not a profit promise. Risk parity can suffer in correlation shocks — keep a cash sleeve.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

                let liveSymbols = Set(portfolio.positions.map { $0.symbol.uppercased() })
                let sizedSymbols = Set(store.riskParity.map { $0.symbol.uppercased() })
                    .union(store.riskParityDropped.map { $0.uppercased() })
                if liveSymbols != sizedSymbols {
                    Text("⚠︎ Holdings changed since the last risk sizing — tap “Balance by risk” again before trading on these targets.")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    rebalancePlanView
                }
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .fill(DS.Bezel.cardFill)
                .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    /// The concrete rebalance-trades block, computed ONLY over symbols that are BOTH
    /// FX-convertible AND actually sized by risk parity (see the scoping comment at the call
    /// site). Split out so the set-intersection logic stays readable and independently checkable.
    @ViewBuilder private var rebalancePlanView: some View {
        // Named constant so the band value is passed explicitly to plan() AND interpolated
        // into the copy — if the engine default ever changes, one edit keeps them in sync.
        let rebalBand: Double = 0.02
        let rebalFX = fxRatesToUSD
        let targetSymbols = Set(store.riskParity.map { $0.symbol.uppercased() })
        // Exclude unpriced holdings (no live quote) rather than falling back to cost basis:
        // substituting cost basis fabricates a value that distorts every other weight and the
        // trade sizes (mirrors portfolioTotals' explicit "substituting cost basis would fabricate
        // value" exclusion). The unpricedHoldings list already names them at the headline total.
        let rebalHoldings = portfolio.positions.compactMap { p -> (symbol: String, value: Double)? in
            guard targetSymbols.contains(p.symbol.uppercased()),
                  let price = currentPrice(p.symbol),
                  let rate = rebalFX[conversionCurrencyForSymbol(p.symbol)] else { return nil }
            return (symbol: p.symbol,
                    value: holdingValue(p.symbol, perShare: price, shares: p.shares) * rate)
        }
        let holdingSymbols = Set(rebalHoldings.map { $0.symbol.uppercased() })
        // Sum target weights for multi-lot same-symbol entries (+ not first-wins) so a
        // two-lot AAPL position gets its full combined target, not just the first lot's.
        let rebalTargets = Dictionary(store.riskParity.filter { holdingSymbols.contains($0.symbol.uppercased()) }
                                        .map { ($0.symbol, $0.targetWeight) },
                                      uniquingKeysWith: +)
        let fxExcluded = store.riskParity.map(\.symbol).filter { !holdingSymbols.contains($0.uppercased()) }
        if !fxExcluded.isEmpty {
            Text("⚠︎ \(fxExcluded.joined(separator: ", ")) excluded from the trade plan — no tracked FX rate to convert to USD.")
                .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let plan = StockSageRebalance.plan(holdings: rebalHoldings, targets: rebalTargets, band: rebalBand) {
                    if plan.isBalanced {
                        Text("✓ Within \(Int(rebalBand * 100))% of target — no rebalance needed.")
                            .font(.caption2).foregroundStyle(DS.Palette.successSoft)
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("To rebalance (≈$ trades, ignores costs/taxes):")
                                .font(.system(size: mvFont9, weight: .semibold)).foregroundStyle(.secondary)
                            ForEach(plan.trades) { t in
                                Text("\(t.action) \(String(format: "$%.0f", abs(t.deltaValue))) of \(t.symbol)  (\(String(format: "%.0f%%→%.0f%%", t.currentWeight * 100, t.targetWeight * 100)))")
                                    .font(.system(size: mvFont9, design: .monospaced))
                                    .foregroundStyle(Self.signedMetricColor(positive: t.deltaValue > 0))
                            }
                        }
                    }
                }
    }

    private func parityRow(_ t: RiskParityTarget) -> some View {
        let targetPct = String(format: "%.0f%%", t.targetWeight * 100)
        return HStack(spacing: 10) {
            Text(t.symbol).font(.system(size: mvFont13, weight: .bold, design: .rounded))
                .foregroundStyle(.white).frame(width: 70, alignment: .leading).lineLimit(1)
            Text(String(format: "vol %.0f%%", t.volatility * 100)).font(.caption2).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text("target \(targetPct)")
                .font(.system(size: mvFont12, weight: .semibold)).foregroundStyle(.white)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, DS.Space.sm).padding(.vertical, 7)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(t.symbol), vol \(Int((t.volatility * 100).rounded())) percent, target \(Int((t.targetWeight * 100).rounded())) percent")
    }

    // MARK: Allocation breakdown

    private var allocationPanel: some View {
        // Convert to USD before the breakdown (mirrors portfolioTotals/rebalance) — summing currencies
        // at 1:1 skews the asset-class / region slice percentages. Untracked-FX holdings are excluded.
        let allocFX = fxRatesToUSD
        // Exclude unpriced holdings (no live quote) rather than falling back to cost basis —
        // a possibly years-old basis price distorts every slice percentage with no caveat.
        // These holdings are already named by unpricedHoldings at the headline total.
        let holdings = portfolio.positions.compactMap { p -> (symbol: String, value: Double)? in
            guard let price = currentPrice(p.symbol),
                  let rate = allocFX[conversionCurrencyForSymbol(p.symbol)] else { return nil }
            return (symbol: p.symbol,
                    value: holdingValue(p.symbol, perShare: price, shares: p.shares) * rate)
        }
        let alloc = StockSageAllocation.breakdown(holdings)
        return VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "chart.bar.doc.horizontal.fill").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Allocation").font(DS.Typography.titleM).foregroundStyle(.white)
                    Text("Where the money sits — by asset class, region and sector.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            allocationGroup("By asset class", alloc.byClass)
            allocationGroup("By region", alloc.byRegion)
            allocationGroup("By sector", StockSageAllocation.slices(holdings, by: StockSageSector.sector))
            if alloc.topClassConcentration > 0.6 {
                Text("⚠︎ \(Int(alloc.topClassConcentration * 100))% in one asset class — concentrated.")
                    .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
            }

            // Currency exposure — only worth showing when there's an actual FX dimension.
            // Exclude unpriced holdings (no live quote) rather than falling back to cost basis;
            // a stale basis price would distort every currency-exposure slice with no caveat.
            let ccyHoldings = portfolio.positions.compactMap { pos -> (value: Double, currency: String)? in
                guard let price = currentPrice(pos.symbol) else { return nil }
                let raw = price * pos.shares
                return (value: StockSageCurrency.majorUnitValue(symbol: pos.symbol, rawValue: raw),
                        currency: conversionCurrencyForSymbol(pos.symbol))
            }
            let fxRates: [String: Double] = Dictionary(uniqueKeysWithValues:
                Set(ccyHoldings.map(\.currency)).subtracting(["USD"]).compactMap { ccy -> (String, Double)? in
                    fxRateToUSD(ccy).map { (ccy, $0) }
                })
            // Show the FX section whenever there is real FX risk, not just when the book spans
            // multiple currencies: a 100%-GBP book has count == 1 but hasFXRisk is true and the
            // concentration warning MUST fire (hiding it is the worst case — maximal exposure).
            if let cb = StockSageCurrency.breakdown(holdings: ccyHoldings, ratesToBase: fxRates, base: "USD"),
               cb.hasFXRisk || cb.exposures.count > 1 || !cb.unpriced.isEmpty {
                Text("Currency exposure (base USD)").font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)
                ForEach(cb.exposures) { e in
                    HStack(spacing: DS.Space.sm) {
                        Text(e.currency).font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white).frame(width: 46, alignment: .leading)
                        Text(String(format: "%.0f%%", e.weight * 100)).font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        Text(e.baseValue.formatted(.number.precision(.fractionLength(0)))).font(.caption2).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(e.currency): \(Int((e.weight * 100).rounded())) percent of the priced book")
                }
                if let c = cb.concentration {
                    Text("⚠︎ \(Int(c.weight * 100))% in \(c.currency) — FX risk (currency moves swing your USD value).")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                }
                if !cb.unpriced.isEmpty {
                    Text("Unpriced (track \(cb.unpriced.first ?? "")USD=X to convert): \(cb.unpriced.joined(separator: ", ")) — excluded from the split.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Text("Local prices assumed in each market's currency (London .L in pence may distort). Rates are snapshots; FX moves are real, un-modeled risk.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .fill(DS.Bezel.cardFill)
                .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    private func allocationGroup(_ title: String, _ slices: [AllocationBreakdown.Slice]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)
            ForEach(slices) { s in
                #if os(iOS)
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(s.label) · \(Int((s.fraction * 100).rounded()))%")
                        .font(.callout).foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.08)).frame(height: 6)
                            Capsule().fill(DS.Palette.accent)
                                .frame(width: max(4, geo.size.width * s.fraction), height: 6)
                        }
                    }.frame(height: 6)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(s.label) \(Int((s.fraction * 100).rounded())) percent")
                #else
                HStack(spacing: DS.Space.sm) {
                    Text(s.label).font(.system(size: mvFont11)).foregroundStyle(.white)
                        .frame(width: 92, alignment: .leading).lineLimit(1)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.08)).frame(height: 6)
                            Capsule().fill(DS.Palette.accent)
                                .frame(width: max(4, geo.size.width * s.fraction), height: 6)
                        }
                    }
                    .frame(height: 6)
                    Text(String(format: "%.0f%%", s.fraction * 100))
                        .font(.caption2).foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(s.label) \(Int((s.fraction * 100).rounded())) percent")
                #endif
            }
        }
    }

    // MARK: Correlation heatmap

    @ViewBuilder private var correlationHeatmapPanel: some View {
        if let c = store.correlation, c.symbols.count >= 2 {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack(spacing: DS.Space.sm) {
                    Image(systemName: "square.grid.3x3.fill").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accentText)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Correlation matrix").font(DS.Typography.titleM).foregroundStyle(DS.Palette.textPrimary)
                            .help(StockSageGlossary.heatmapHelp)
                        Text("Signed values describe the last-computed sample; color is supplementary.")
                            .font(.caption).foregroundStyle(DS.Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
                CorrelationMatrixView(matrix: c)
            }
            .padding(DS.Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .fill(DS.Bezel.cardFill)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            )
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
            // .contain (not .combine) so the per-cell correlation labels above survive as children.
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Correlation matrix, \(c.symbols.count) symbols")
        }
    }

    // MARK: Trade journal

    private func rTxt(_ r: Double) -> String { String(format: "%+.2fR", r) }

    private var forwardScoreboardPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "gauge.with.dots.needle.33percent").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Forward scoreboard").font(DS.Typography.titleM).foregroundStyle(.white)
                    Text("The engine's paper track, marked forward — vs the trades you actually take.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }

            if let error = paperStore.lastError {
                Text(error).font(.caption).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !paperStore.hasLoadedRecords {
                Text("Paper history and scoreboard unavailable. Saved records could not be verified; this is not an empty paper book.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let sb = paperStore.scoreboard {
                // Two bounds that BRACKET the truth. Closed-only over-represents fast losers; the
                // full-book mark leans optimistic (open winners can reverse). Neither is an edge claim.
                HStack(spacing: 1) {
                    scoreCell(title: "Closed only", value: sb.realizedN > 0 ? rTxt(sb.realizedAvgR) : "—",
                              sub: "\(sb.realizedN) resolved", tint: sb.realizedAvgR < 0 ? DS.Palette.dangerSoft : .white)
                    scoreCell(title: "Full book", value: rTxt(sb.fullAvgR),
                              sub: "\(sb.fullN) marked", tint: sb.fullAvgR < 0 ? DS.Palette.dangerSoft : DS.Palette.successSoft)
                    scoreCell(title: "Resolved", value: String(format: "%.0f%%", sb.resolvedFrac * 100),
                              sub: "\(sb.openMarked) open marked", tint: .white)
                }
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
                Text("The truth sits between the two. Only \(String(format: "%.0f%%", sb.resolvedFrac * 100)) has closed, and stops resolve before targets, so “closed only” over-states the loss; the full-book mark counts open positions at their latest daily close (unrealized — they can still reverse). Both are typically ≈0 — the engine's value is risk-discipline, not a proven edge.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                // DATE the full-book bound. The marks are daily closes, so on a weekend, a holiday,
                // or a cache-served symbol one can be a week old — "current price" was simply false.
                // Nil as-of fails CLOSED (says it cannot be verified) rather than implying today.
                if let markLine = MarketsView.markAsOfLine(oldest: sb.oldestMarkAsOf,
                                                           unknownCount: sb.marksWithUnknownAsOf,
                                                           marked: sb.openMarked, now: Date()) {
                    Text(markLine).font(.caption2)
                        .foregroundStyle(sb.marksWithUnknownAsOf > 0 ? DS.Palette.warningSoft : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let wk = StockSagePaperTrader.weeklyDigest(paperStore.trades, asOf: Date()) {
                    Text(String(format: "This week: %d close%@ (%dW) %+.2fR · last week: %d (%dW) %+.2fR — closed-only, same selection bias as above.",
                                wk.thisCloses, wk.thisCloses == 1 ? "" : "s", wk.thisWins, wk.thisNetR,
                                wk.lastCloses, wk.lastWins, wk.lastNetR))
                        .font(.caption2).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                }
                // Corporate-action transparency (CLBK 2.2:1 incident): rebases are value-preserving
                // but must never be silent — a split-spanning book that says nothing looks doctored.
                let rebasedCount = paperStore.trades.filter { $0.note?.contains("[rebased") == true }.count
                if rebasedCount > 0 {
                    Text("\(rebasedCount) position\(rebasedCount == 1 ? "" : "s") auto-rebased for corporate actions (splits) — value-preserving re-basing; without it a split fabricates a catastrophic fake stop-out.")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                }
            } else if paperStore.trades.isEmpty {
                Text("No retained legacy paper trades. New research saves 7/14-day predictions in Saved research.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 10)
            } else {
                let openCount = paperStore.open.count
                let closedCount = paperStore.closed.count
                let since = paperStore.trades.map(\.openedAt).min()
                    .map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "—"
                VStack(alignment: .leading, spacing: 3) {
                    Text("Legacy paper history since \(since): \(openCount) simulated position\(openCount == 1 ? "" : "s") recorded open · \(closedCount) closed.")
                        .font(.caption).foregroundStyle(.white)
                    Text("Automatic entries, marking and exits have stopped. These retained results use the original cost assumptions and remain separate from your real journal and win-rate calibration.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            }

            if paperStore.hasLoadedRecords, !paperStore.trades.isEmpty {
                Group {
                    if let fwd = paperStore.forwardStats {
                        let shownPct = Double(Int(fwd.deflated.dsr * 1000)) / 10
                        Text(String(format: "Path to a proven edge: forward DSR %.1f%% on %d closed — %@ the DSR > 0.95 promotion bar. Closed-only read (%d still open): stops resolve before targets, so early it over-states the loss; it firms up as the book resolves.",
                                    shownPct, fwd.closed,
                                    fwd.passesForwardBar ? "currently above" : "below",
                                    paperStore.open.count))
                    } else {
                        let closedWithR = paperStore.closed.compactMap(\.realizedR).count
                        Text("Path to a proven edge: \(closedWithR) of the 4 closes needed for a first forward DSR read (promotion bar: DSR > 0.95). Performance decides, not time — most strategies never pass.")
                    }
                }
                .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .help(StockSageDeflatedSharpe.caveat)
            }

            let ownEdge = journal.edgeStats
            if !journal.hasLoadedRecords {
                Text(journal.lastError ?? "Journal unavailable; the comparison cannot be verified.")
                    .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
            } else if ownEdge.closedWithR > 0, paperStore.hasLoadedRecords {
                Text("Your own realized track: \(rTxt(ownEdge.expectancyR)) over \(ownEdge.closedWithR) closed — \(paperStore.scoreboard.map { ownEdge.expectancyR > $0.realizedAvgR ? "ahead of the engine so far" : "behind the engine so far" } ?? "logged"). Both small; read at ~100 each.")
                    .font(.caption2).foregroundStyle(DS.Palette.accentText).fixedSize(horizontal: false, vertical: true)
            } else if journal.trades.isEmpty {
                Text("Your journal is empty. Choose Journal from Portfolio view to record your trades and compare your measured results with the engine's forward record.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if ownEdge.closedWithR == 0 {
                Text("No qualifying closed results yet — your journal records are present, but a measured comparison needs closed trades with a valid realized R.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            Text(StockSagePaperTrader.caveat)
                .font(.system(size: mvFont10)).foregroundStyle(.secondary.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Space.md)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .fill(DS.Bezel.cardFill)
                .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    private func scoreCell(title: String, value: String, sub: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased()).font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary).tracking(0.5)
            Text(value).font(.system(size: mvFont16, weight: .bold, design: .rounded)).foregroundStyle(tint)
                .contentTransition(.numericText())
            Text(sub).font(.system(size: mvFont10)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(DS.Palette.surfaceAlt)
    }

    private var tradeJournalPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "book.closed.fill").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Trade journal").font(DS.Typography.titleM).foregroundStyle(.white)
                        .help(StockSageGlossary.journalHelp)
                    Text("Log the trades you actually take, then close them to build your realized track record.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if !journal.trades.isEmpty {
                    Button {
                        do { PlatformClipboard.copy(try StockSageJournalCSV.csv(journal.trades)) }
                        catch { journalDataFeedback = error.localizedDescription }
                    } label: {
                        Text("Copy CSV").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Copy the whole journal as CSV (Excel / Sheets / Python-ready). CSV is LOSSY — it omits conviction and every planned/fill price; the JSON backup keeps them.")
                }
                #if os(macOS)
                Menu {
                    #if os(macOS)
                    Button("Import CSV…") {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
                        panel.allowsMultipleSelection = false
                        guard panel.runModal() == .OK, let url = panel.url else { return }
                        let csv: String
                        do { csv = try String(contentsOf: url, encoding: .utf8) }
                        catch {
                            journalDataFeedback = "Import failed: couldn't read this CSV as UTF-8. \(error.localizedDescription)"
                            return
                        }
                        let preview = StockSageJournalCSVImport.preview(csv, existing: journal.trades)
                        let result = journal.importNew(preview.trades)
                        var message = "Imported \(result.added) trade\(result.added == 1 ? "" : "s")"
                        if preview.skipped > 0 { message += ", skipped \(preview.skipped) duplicate\(preview.skipped == 1 ? "" : "s")" }
                        if preview.errors.isEmpty { message += "." }
                        else { message += "; \(preview.errors.count) row\(preview.errors.count == 1 ? "" : "s") failed (first: line \(preview.errors[0].line) — \(preview.errors[0].reason))." }
                        if result.rejected > 0 { message += " \(result.rejected) parsed record(s) could not be saved." }
                        if result.added > 0 { message += " Imported rows carry no conviction and no planned/fill prices — CSV omits them; Restore backup… (JSON) keeps them." }
                        journalDataFeedback = message
                    }
                    Divider()
                    Button("Export backup…") {
                        let panel = NSSavePanel()
                        panel.allowedContentTypes = [.json]
                        panel.nameFieldStringValue = "stocksage-backup.json"
                        guard panel.runModal() == .OK, let url = panel.url else { return }
                        do {
                            try StockSageBackup.save(to: url, journal: journal,
                                portfolio: portfolio, store: store)
                            journalDataFeedback = "Backup saved (journal, portfolio, watchlist, price alerts)."
                        }
                        catch { journalDataFeedback = "Backup failed: \(error.localizedDescription)" }
                    }
                    Button("Restore backup…") {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [.json]
                        panel.allowsMultipleSelection = false
                        guard panel.runModal() == .OK, let url = panel.url else { return }
                        guard let data = try? Data(contentsOf: url) else {
                            journalDataFeedback = "Restore failed: couldn't read the file."; return
                        }
                        switch StockSageBackup.restore(from: data, journal: journal, portfolio: portfolio, store: store) {
                        case .success(let summary):
                            journalDataFeedback = summary.message
                        case .failure(let err):
                            if case .restoreDurabilityUnconfirmed = err {
                                journalDataFeedback = err.localizedDescription
                            } else {
                                journalDataFeedback = "Restore failed: \(err.localizedDescription)"
                            }
                        }
                    }
                    #endif
                } label: {
                    Text("Data").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton).fixedSize()
        .help("Import a journal CSV or back up and restore journal entries, portfolio holdings, watchlist and price alerts. Backups omit settings and credentials.")
                #else
                Menu {
                    switch Result(catching: { try StockSageJournalCSV.csv(journal.trades) }) {
                    case .success(let csv):
                        ShareLink(item: csv, preview: SharePreview("StockSage journal (CSV)")) {
                            Label("Share journal CSV", systemImage: "square.and.arrow.up")
                        }
                    case .failure(let error):
                        Button("CSV export unavailable") { journalDataFeedback = error.localizedDescription }
                    }
                    switch Result(catching: {
                        try StockSageBackup.export(journal: journal,
                            portfolio: portfolio, store: store)
                    }) {
                    case .success(let data):
                        ShareLink(item: StockSageBackup.JSONExport(data: data),
                                  preview: SharePreview("StockSage backup (JSON)")) {
                            Label("Share journal, portfolio, watchlist & price alerts (JSON)", systemImage: "externaldrive.badge.icloud")
                        }
                    case .failure(let error):
                        Button {
                            journalDataFeedback = "Backup failed: \(error.localizedDescription)"
                        } label: {
                            Label("Backup unavailable — show error", systemImage: "exclamationmark.triangle")
                        }
                    }
                    Divider()
                    Button { showRestoreImporter = true } label: {
                        Label("Restore backup…", systemImage: "square.and.arrow.down")
                    }
                } label: {
                    Text("Data").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.secondary)
                }
                .fileImporter(isPresented: $showRestoreImporter, allowedContentTypes: [.json]) { result in
                    // Same four-collection merge as macOS; existing records win, counts are actual adds.
                    let url: URL
                    switch result {
                    case .success(let selected): url = selected
                    case .failure(let error):
                        let failure = error as NSError
                        if failure.domain != NSCocoaErrorDomain || failure.code != NSUserCancelledError {
                            journalDataFeedback = "Restore failed: \(error.localizedDescription)"
                        }
                        return
                    }
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url) else {
                        journalDataFeedback = "Restore failed: couldn't read the file."; return
                    }
                    switch StockSageBackup.restore(from: data, journal: journal, portfolio: portfolio, store: store) {
                    case .success(let summary):
                        journalDataFeedback = summary.message
                    case .failure(let err):
                        if case .restoreDurabilityUnconfirmed = err {
                            journalDataFeedback = err.localizedDescription
                        } else {
                            journalDataFeedback = "Restore failed: \(err.localizedDescription)"
                        }
                    }
                }
                #endif
                Button { withAnimation(.easeOut(duration: 0.15)) { showAddTrade.toggle() } } label: {
                    HStack(spacing: 5) {
                        Image(systemName: showAddTrade ? "xmark" : "plus").font(.system(size: mvFont10, weight: .bold))
                        Text(showAddTrade ? "Close" : "Log trade").font(.system(size: mvFont11, weight: .semibold))
                    }
                    .foregroundStyle(.white).padding(.horizontal, 11).padding(.vertical, 6)
                    .background(DS.Palette.accent, in: Capsule())
                }.buttonStyle(LuxPressStyle())
            }

            if let journalDataFeedback {
                Text(journalDataFeedback).font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error = journal.lastError {
                Text(error).font(.caption).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !journal.invalidClosures.isEmpty {
                Text("\(journal.invalidClosures.count) retained record(s) have inconsistent closure data. They are excluded from realized results; position status and exposure totals may be incomplete. Verify the broker statement. Export retains the original fields.")
                    .font(.caption).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(journal.invalidClosures) { trade in
                    Text("\(trade.symbol): \(trade.closureError ?? "Closure needs review")")
                        .font(.caption).foregroundStyle(DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            lossLimitBanner   // STOP-TRADING / approaching-limit circuit breaker (above system-health)

            if showAddTrade { addTradeForm }
            if !journal.hasLoadedRecords {
                Text("Journal analytics unavailable until the saved trades can be read. Retained records and loss-limit warnings are not cleared.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
            if let health = journal.systemHealth {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: healthIcon(health.verdict)).font(.system(size: mvFont11)).foregroundStyle(healthColor(health.verdict))
                    Text(health.verdict.rawValue).font(.system(size: mvFont11, weight: .bold)).foregroundStyle(Self.signedMetricColor(positive: health.verdict != .negative, positiveColor: healthColor(health.verdict)))
                    Text(health.reason).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }

            // Realized stats (closed trades only).
            let s = journal.stats
            if s.closed > 0 {
                LazyVGrid(columns: financialMetricColumns, alignment: .leading, spacing: DS.Space.md) {
                    ideaMetric("Closed", "\(s.closed)")
                    ideaMetric("Win", String(format: "%.0f%%", s.winRate * 100),
                               color: Self.signedMetricColor(positive: s.winRate >= 0.5))
                    ideaMetric("Total R", String(format: "%+.2f", s.totalR),
                               color: Self.signedMetricColor(positive: s.totalR >= 0))
                    ideaMetric("Avg R", String(format: "%+.2f", s.avgR),
                               color: Self.signedMetricColor(positive: s.avgR >= 0))
                    ideaMetric("Realized P&L", realizedProfitText(s),
                               color: s.profitSymbol == nil ? DS.Palette.warningSoft
                                    : Self.signedMetricColor(positive: s.totalProfit >= 0))
                        .help(s.profitSymbol == nil
                            ? "Closed trades span multiple currencies — a single total can't be summed honestly; see each trade's own P&L below."
                            : "Closed trades only — a record, not a promise of future results.")
                }
                let edge = journal.edgeStats
                if edge.closedWithR > 0 {
                    LazyVGrid(columns: financialMetricColumns, alignment: .leading, spacing: DS.Space.md) {
                        ideaMetric("Expectancy", String(format: "%+.2fR", edge.expectancyR),
                                   color: Self.signedMetricColor(positive: edge.expectancyR >= 0))
                        ideaMetric("Avg win", edge.avgWinR > 0 ? String(format: "+%.2fR", edge.avgWinR) : "—",
                                   color: edge.avgWinR > 0 ? DS.Palette.successSoft : .white)
                        ideaMetric("Avg loss", edge.avgLossR > 0 ? String(format: "−%.2fR", edge.avgLossR) : "—",
                                   color: Self.signedMetricColor(positive: edge.avgLossR <= 0, positiveColor: .white))
                        ideaMetric("Payoff", edge.payoffRatio > 0 ? String(format: "%.2f", edge.payoffRatio) : "—")
                        ideaMetric("PF", edge.profitFactor.map { String(format: "%.2f", $0) } ?? "—",
                                   // nil means no losing trades — the engine treats this as pfStrong (∞).
                                   // ?? 0 was turning nil into 0 and falsely painting "—" danger red.
                                   color: Self.signedMetricColor(positive: edge.profitFactor.map { $0 >= 1 } ?? true))
                    }
                    if let pf = edge.profitFactor {
                        Text(String(format: "Profit factor %.2f — for every 1R you lost, you won %.2fR (>1 = net positive). R-based; a record, not a promise.", pf, pf))
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Expectancy = R you make per trade on average. Positive = the system has paid you so far; it's a record, not a promise.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    let excludedNoR = journal.closed.count - edge.closedWithR
                    if excludedNoR > 0 {
                        Text("\(excludedNoR) closed trade\(excludedNoR == 1 ? "" : "s") excluded from the edge — no usable R (entry == stop, or no exit price recorded).")
                            .font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    }
                    if let ci = journal.expectancyCI {
                        Text(ci.note).font(.caption2)
                            .foregroundStyle(ci.isSignificant ? DS.Palette.successSoft : DS.Palette.warningSoft)
                            .fixedSize(horizontal: false, vertical: true)
                        if let sig = journal.tradesToSignificance, sig.more > 0 {
                            Text(ci.expectancyR >= 0
                                 ? "≈ \(sig.more) more trades to confirm the edge at 2σ (95%)."
                                 : "≈ \(sig.more) more trades to 2σ-confirm the current expectancy — which is NEGATIVE: that would confirm a losing record, not an edge.")
                                .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        if let trend = journal.expectancyTrend {
                            Text(String(format: "Recent %+.2fR vs early %+.2fR — %@.", trend.recentR, trend.earlyR, trend.direction.rawValue))
                                .font(.caption2)
                                .foregroundStyle(trend.direction == .improving ? DS.Palette.successSoft
                                                 : (trend.direction == .fading ? DS.Palette.dangerSoft : .secondary))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if let streak = journal.streakSummary {
                    let run = streak.streakCount == 0 ? "—"
                        : "\(streak.streakCount) \(streak.streakIsWin ? "win" : "loss")\(streak.streakCount == 1 ? "" : (streak.streakIsWin ? "s" : "es"))"
                    Text(String(format: "Best %+.2fR (%@) · worst %+.2fR (%@) · current run: %@",
                                streak.bestR, streak.bestSymbol, streak.worstR, streak.worstSymbol, run))
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if let hp = journal.holdingPeriod {
                    Text(hp.note).font(.caption2)
                        .foregroundStyle(hp.ridingLosers ? DS.Palette.warningSoft : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let risk = journal.equityRisk {
                    Text(String(format: "Worst losing run: %d · max drawdown −%.2fR (your realized path so far).",
                                risk.maxConsecutiveLosses, risk.maxDrawdownR))
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let riskFrac = parsedRiskFraction {
                        if let dd = StockSageRiskOfRuin.scenario(losses: risk.maxConsecutiveLosses, fraction: riskFrac) {
                            Text(String(format: "Stay in the game: %d 1R stops in a row at %g%%/trade ≈ −%.1f%% to the account — %@",
                                        dd.losses, riskFrac * 100, dd.drawdownPct * 100,
                                        dd.isSteep ? "size down; surviving variance is how velocity compounds."
                                                   : "survivable — staying in the game is what lets velocity pay off."))
                                .font(.caption2)
                                .foregroundStyle(dd.isSteep ? DS.Palette.warningSoft : .secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .help(StockSageGlossary.explain(.drawdownSurvival))
                        }
                        // Forward-looking ruin DISTRIBUTION — bootstraps YOUR realized R into many
                        // simulated futures at your configured risk %, the complement to the single
                        // historical path above. nil under 20 R-defined trades (the engine self-gates).
                        if let mc = StockSageMonteCarloRuin.simulate(journal.trades, riskFraction: riskFrac) {
                            Text(String(format: "Forward ruin risk (%d sims @ %g%%/trade): P(ruin: equity halves within 100 trades) %.1f%% · P(>20%% drawdown) %.0f%% · max drawdown ~%.0f%% typical, %.0f%% 95th-pct — bootstrapped from your %d closed trades.",
                                        mc.sims, riskFrac * 100, mc.pRuin * 100, mc.p20DrawdownProb * 100,
                                        mc.medianMaxDD * 100, mc.p95MaxDD * 100, mc.sampleSize))
                                .font(.caption2)
                                .foregroundStyle(mc.pRuin > 0.05 ? DS.Palette.warningSoft : .secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .help(StockSageMonteCarloRuin.caveat)
                                // A11Y_BUGHUNT #6: VoiceOver read the literal format string — at
                                // spoken as at-sign, middle dots dropped, P(ruin) as bare letters
                                // with lost parens. Same figures, speech-safe phrasing; the
                                // engine caveat moves to the hint (hover .help kept for sighted).
                                .accessibilityLabel(String(format: "Forward ruin risk from %d simulations at %g percent risk per trade. Probability of ruin, meaning equity halving within 100 trades, %.1f percent. Probability of a drawdown over 20 percent, %.0f percent. Typical maximum drawdown %.0f percent, 95th percentile %.0f percent. Bootstrapped from your %d closed trades.",
                                        mc.sims, riskFrac * 100, mc.pRuin * 100, mc.p20DrawdownProb * 100,
                                        mc.medianMaxDD * 100, mc.p95MaxDD * 100, mc.sampleSize))
                                .accessibilityHint(StockSageMonteCarloRuin.caveat)
                        }
                    } else {
                        Text("Enter risk % to estimate drawdown survival.")
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let comp = journal.compounding, comp.multiples.count >= 2 {
                    let up = comp.finalMultiple >= 1
                    VStack(alignment: .leading, spacing: 3) {
                        Text(comp.isRuined
                             ? String(format: "Wiped out at %.0f%%/trade — the account hit ruin on this or an earlier trade.", comp.fraction * 100)
                             : String(format: "Compounded to ×%.2f at %.0f%%/trade", comp.finalMultiple, comp.fraction * 100))
                            .font(.system(size: mvFont11, weight: .semibold))
                            .foregroundStyle(Self.signedMetricColor(positive: up))
                        Sparkline(values: comp.multiples)
                            .stroke(up ? DS.Palette.successSoft : DS.Palette.danger,
                                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                            .frame(height: 26).opacity(0.9)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(comp.isRuined
                                ? "Compounding curve, wiped out"
                                : String(format: "Compounding curve, currently ×%.2f", comp.finalMultiple))
                        Text("Your OWN logged R compounded at a fixed risk % — the past path of your trades, NOT a projection of future returns.")
                            .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .help(StockSageGlossary.explain(.compounding))
                }
                if journal.closed.count >= 20,
                   let proj = StockSageJournal.projectGrowth(expectancyR: journal.edgeStats.expectancyR, trades: 100, fraction: 0.01) {
                    Text(String(format: "What-if (HYPOTHETICAL): at your measured %+.2fR/trade & 1%%/trade, 100 trades ≈ ×%.2f. %@",
                                proj.expectancyR, proj.multiple, MoneyVelocityCopy.growthProjection))
                        .font(.caption2)
                        .foregroundStyle(.secondary)   // neutral: a hypothetical projection, not a warning or a promise
                        .fixedSize(horizontal: false, vertical: true)
                        .help("A deterministic compounding of your measured average R — it ignores variance and drawdown, which make the real path lower and bumpier. Not advice, not a forecast.")
                }
                if let dist = journal.rDistribution, dist.total >= 3 {
                    let maxC = max(dist.bins.map(\.count).max() ?? 1, 1)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("R-multiple distribution").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                        HStack(alignment: .bottom, spacing: DS.Space.sm) {
                            ForEach(dist.bins.indices, id: \.self) { i in
                                let bin = dist.bins[i]
                                VStack(spacing: 2) {
                                    Text("\(bin.count)").font(.system(size: mvFont8)).foregroundStyle(.secondary)
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(i < 2 ? DS.Palette.danger : DS.Palette.successSoft)
                                        .frame(width: 26, height: max(2, CGFloat(bin.count) / CGFloat(maxC) * 26))
                                    Text(bin.label).font(.system(size: mvFont7)).foregroundStyle(.secondary)
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(bin.label): \(bin.count) trades")
                            }
                            Spacer(minLength: 0)
                        }
                        if StockSageJournal.bucketReliability(closedWithR: dist.total).isReliable {
                            Text(dist.shapeNote)
                                .font(.system(size: mvFont9))
                                .foregroundStyle(dist.skewness < -0.2 ? DS.Palette.warningSoft : .secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .help("Skew of your realized-R outcomes. Left-skewed (rare big losses) is fragile even at a positive average; right-skewed (rare big wins) is robust. Skew \(String(format: "%.2f", dist.skewness)), kurtosis \(String(format: "%.2f", dist.kurtosis)).")
                        } else {
                            Text("Shape (skew) needs ≥5 closed trades to read — \(dist.total) so far.")
                                .font(.system(size: mvFont9)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                let months = journal.monthlyPnL
                if months.count >= 2 {
                    Text("By month").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                    ForEach(months.prefix(6)) { mo in
                        HStack(spacing: DS.Space.sm) {
                            Text(mo.month).font(.system(size: mvFont11)).foregroundStyle(.white).frame(width: 72, alignment: .leading)
                            Text("\(mo.trades) tr").font(.caption2).foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%+.2fR", mo.totalR)).font(.system(size: mvFont11, weight: .semibold))
                                .foregroundStyle(mo.totalR >= 0 ? DS.Palette.successSoft : DS.Palette.dangerSoft)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .frame(minWidth: 60, alignment: .trailing)
                        }
                    }
                }
                ExecutionQualityPanel(trades: journal.trades)
                let years = journal.yearlyPnL
                if !years.isEmpty {
                    Text("By year (realized — record-keeping, not tax advice)")
                        .font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)
                    ForEach(years) { yr in
                        HStack(spacing: DS.Space.sm) {
                            Text(yr.year).font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white).frame(width: 48, alignment: .leading)
                            Text("\(yr.trades) tr · \(Int(yr.winRate * 100))% win").font(.caption2).foregroundStyle(.secondary)
                            Spacer()
                            Text(yr.profitCurrency.map { StockSageCurrency.signedAmount(yr.realizedDollars, currency: $0) } ?? "mixed")
                                .font(.system(size: mvFont11, weight: .semibold))
                                .foregroundStyle(yr.profitSymbol == nil ? DS.Palette.warningSoft
                                     : Self.signedMetricColor(positive: yr.realizedDollars >= 0))
                                .help(yr.profitSymbol == nil ? "This year's trades span multiple currencies — a single total can't be summed honestly." : "")
                            // width (NOT minWidth), unlike the month/side/sector R columns below: this
                            // is the only journal row where another figure (realizedDollars, just
                            // above, no frame of its own) precedes the trailing R text in the same
                            // HStack — minimumScaleFactor already prevents truncation at 56pt, but a
                            // GROWING frame would push realizedDollars left as the R string widens,
                            // breaking its constant-x alignment across year rows. The fixed width is
                            // what keeps the dollars column aligned, not the scale factor.
                            Text(String(format: "%+.1fR", yr.totalR)).font(.caption2).foregroundStyle(.secondary)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .frame(width: 56, alignment: .trailing)
                        }
                    }
                }
                let sides = journal.sideStats
                if sides.count == 2 {
                    Text("By side").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                    ForEach(sides) { s in
                        let rel = StockSageJournal.reliability(s)
                        HStack(spacing: DS.Space.sm) {
                            Text(s.side.rawValue).font(.system(size: mvFont11)).foregroundStyle(.white).frame(width: 60, alignment: .leading)
                            Text(rel.isReliable
                                 ? "\(s.trades) tr · \(Int(s.winRate * 100))% win · \(String(format: "%+.2f", s.avgR))R avg"
                                 : "\(s.trades) tr · \(rel.tooFewLabel)")
                                .font(.caption2).foregroundStyle(rel.isReliable ? Color.secondary : DS.Palette.warningSoft)
                            Spacer()
                            Text(String(format: "%+.2fR", s.totalR)).font(.system(size: mvFont11, weight: .semibold))
                                .foregroundStyle(s.totalR >= 0 ? DS.Palette.successSoft : DS.Palette.dangerSoft)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .frame(minWidth: 60, alignment: .trailing)
                        }
                    }
                }
                let sectors = journal.sectorPnL
                if sectors.count >= 2 {
                    Text("By sector").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                    ForEach(sectors) { sec in
                        let rel = StockSageJournal.reliability(sec)
                        HStack(spacing: DS.Space.sm) {
                            Text(sec.sector).font(.system(size: mvFont11)).foregroundStyle(.white)
                                .frame(width: 96, alignment: .leading).lineLimit(1)
                            Text(rel.isReliable ? "\(sec.trades) tr · \(Int(sec.winRate * 100))% win"
                                                : "\(sec.trades) tr · \(rel.tooFewLabel)")
                                .font(.caption2).foregroundStyle(rel.isReliable ? Color.secondary : DS.Palette.warningSoft)
                            Spacer()
                            Text(String(format: "%+.2fR", sec.totalR)).font(.system(size: mvFont11, weight: .semibold))
                                .foregroundStyle(sec.totalR >= 0 ? DS.Palette.successSoft : DS.Palette.dangerSoft)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .frame(minWidth: 60, alignment: .trailing)
                        }
                    }
                }
                if sides.count == 2 || sectors.count >= 2 {
                    Text(StockSageJournal.attributionCaveat)
                        .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if let cal = store.convictionCalibration {
                    let reliability = StockSageJournal.convictionReliability(journal.trades, calibration: cal)
                    if !reliability.isEmpty {
                        Text("Predicted vs your actual (by conviction)")
                            .font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                        ForEach(reliability) { row in
                            let rel = StockSageJournal.bucketReliability(closedWithR: row.n)
                            HStack(spacing: DS.Space.sm) {
                                Text(row.bandLabel).font(.system(size: mvFont11)).foregroundStyle(.white)
                                    .frame(width: 72, alignment: .leading)
                                if rel.isReliable {
                                    Text(String(format: "said %d%% · you %d%% (n=%d)",
                                                Int((row.predicted * 100).rounded()),
                                                Int((row.actualWinRate * 100).rounded()), row.n))
                                        .font(.caption2).foregroundStyle(.secondary)
                                    Spacer()
                                    // delta < 0 ⇒ the model was OPTIMISTIC at this conviction (you won
                                    // less than it promised) — the dangerous direction, tinted as such.
                                    Text(String(format: "%+d pts", Int((row.delta * 100).rounded())))
                                        .font(.system(size: mvFont11, weight: .semibold))
                                        .foregroundStyle(row.delta >= 0 ? DS.Palette.successSoft : DS.Palette.warningSoft)
                                        .frame(minWidth: 56, alignment: .trailing)
                                } else {
                                    Text("said \(Int((row.predicted * 100).rounded()))% · \(rel.tooFewLabel)")
                                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                                    Spacer()
                                }
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(rel.isReliable
                                ? "Conviction \(row.bandLabel): predicted \(Int((row.predicted * 100).rounded())) percent, you realized \(Int((row.actualWinRate * 100).rounded())) percent over \(row.n) trades, \(row.delta >= 0 ? "ahead of" : "behind") the prediction."
                                : "Conviction \(row.bandLabel): predicted \(Int((row.predicted * 100).rounded())) percent, \(rel.tooFewLabel).")
                        }
                        Text("What the engine PREDICTED for each conviction band vs what your closed trades actually did. A negative gap means the model was optimistic there. Descriptive of your record — not a forecast; thin bands read “too few to tell”.")
                            .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if journal.trades.isEmpty {
                Text("No trades logged yet. \"Log trade\" records a decision you made — the journal tracks it, it doesn't endorse it.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                if !journal.open.isEmpty {
                    // Portfolio heat: total open $-at-risk vs account — the exposure ten
                    // "1% risk" trades hide (they're 10% together).
                    // Entry and stop must pass through majorUnitValue (÷100 for .L/.JO pence
                    // quotes) and FX-convert to USD before the $-at-risk comparison against the
                    // account. Trades whose currency has no tracked rate are excluded (mirroring
                    // untrackedFXCurrencies) rather than summed 1:1 against the USD account.
                    if let acct = StockSageInput.positiveAmount(sizerAccount),
                       let heat = StockSagePortfolioHeat.compute(
                            openTrades: portfolioHeatLegs(journal.open),
                            accountSize: acct) {
                        let hc: Color = heat.level == .hot ? DS.Palette.danger
                            : (heat.level == .warm ? DS.Palette.warningSoft : DS.Palette.successSoft)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Image(systemName: "flame.fill").font(.system(size: mvFont11)).foregroundStyle(hc)
                                Text("Portfolio heat — \(heat.verdict)")
                                    .font(.system(size: mvFont9, weight: .medium)).foregroundStyle(Self.signedMetricColor(positive: heat.level != .hot, positiveColor: hc))   // 9pt text: hot → dangerSoft (AA); the flame icon keeps raw danger
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Text(heat.caveat).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Portfolio heat: \(Int(heat.heatPct * 100)) percent of account at open risk across \(heat.openCount) trades")
                    }
                    Text("Open").font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)
                    let urgentActs = StockSageJournal.openActions(journal.open.compactMap { store.journalBasis($0).trade },
                                                                  mark: { currentPrice($0) })
                        .filter(\.isUrgent)
                    ForEach(urgentActs) { act in
                        Text("⚠︎ \(act.symbol) — \(act.kind.rawValue): \(act.detail)")
                            .font(.system(size: mvFont9, weight: .semibold))
                            .foregroundStyle(Self.signedMetricColor(positive: act.kind != .stopHit))
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel("\(act.symbol) \(act.kind.rawValue). \(act.detail)")
                    }
                    if !urgentActs.isEmpty {
                        Text("A crossed level is a trigger, not a fill. These comparisons use a complete dated split check; recorded entries and realized accounting remain unchanged. Verify your broker's position before acting.")
                            .font(.caption2).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(journal.open.filter { $0.closureError == nil }) { journalOpenRow($0) }
                }
                if !journal.closed.isEmpty {
                    Text("Closed").font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)
                    ForEach(journal.closed) { journalClosedRow($0) }
                }
            }

            measuredSlippageLine
            }
            Text(StockSageJournal.caveat).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .fill(DS.Bezel.cardFill)
                .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    /// Realized-vs-assumed execution cost summary — measurement/display only (see the fence on
    /// StockSageJournal.measuredSlippage). Plain caption2 text, no color-coded verdict.
    private var measuredSlippageLine: some View {
        let slip = StockSageJournal.measuredSlippage(journal.trades)
        let text: String
        if let slip, slip.meetsFloor {
            text = String(format: "Measured slippage: median %+.1f bps/leg over %d legs (your fills) — assumed: %.1f bps/leg (half the asset-class spread + slippage). Commissions never move a fill price, so they are in neither figure; this book assumes a further %.1f bps/leg in fees.",
                          slip.medianBps, slip.legs, slip.assumedMedianBpsPerLeg, slip.assumedFeeMedianBpsPerLeg)
        } else {
            let n = slip?.legs ?? 0
            text = "Not enough fill data — enter fill prices to measure your real costs (\(n) of 5 legs)."
        }
        return Text(text).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func healthColor(_ v: SystemHealth.Verdict) -> Color {
        switch v {
        case .strong: return DS.Palette.successSoft
        case .developing: return DS.Palette.accentText
        case .unproven: return DS.Palette.textSecondary
        case .negative: return DS.Palette.danger
        }
    }
    private func healthIcon(_ v: SystemHealth.Verdict) -> String {
        switch v {
        case .strong: return "checkmark.seal.fill"
        case .developing: return "chart.line.uptrend.xyaxis"
        case .unproven: return "questionmark.circle"
        case .negative: return "exclamationmark.triangle.fill"
        }
    }

    private var tomTiltDisclosureSuffix: String {
        MoneyVelocityCopy.tomTiltSuffix(seasonalityPopulated: !store.seasonality.isEmpty)
    }

    private func weeklyGrossHelp(_ base: String, tradingDays: Double? = nil, netFigure: Bool = false) -> String {
        var s = base
        let days = tradingDays ?? StockSageExpectedValue.tradingDaysForLane(store.ideas, holds: velocityHolds, calibration: store.convictionCalibration)
        if var note = StockSageExpectedValue.weeklyTurnoverNote(
            store.ideas, tradingDays: days, holds: velocityHolds, calibration: store.convictionCalibration) {
            if netFigure {
                note = note.replacingOccurrences(
                    of: "every re-entry pays the est. round-trip costs this gross figure excludes",
                    with: "every re-entry pays the est. round-trip costs — already charged in this net figure")
            }
            s += "\n\n" + note
        }
        s += "\n\n" + StockSageRefuseList.policyNote
        return s
    }

    // The loss-limit circuit breaker, surfaced. R-based + loss-streak policy (no account needed):
    // halts after 3 daily / 6 weekly R lost or a 3-loss streak. A behavioral brake, not advice.
    @ViewBuilder private var lossLimitBanner: some View {
        let state = StockSageLossLimit.evaluate(
            closedTrades: journal.trades,
            policy: LossLimitPolicy(maxDailyLossR: 3, maxWeeklyLossR: 6, standDownLossRun: 3),
            now: Date())
        switch state.status {
        case .ok:
            EmptyView()
        case .halted:
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "hand.raised.fill").font(.system(size: mvFont13, weight: .bold)).foregroundStyle(Self.badgeInk)
                    Text("STOP TRADING").font(.system(size: mvFont12, weight: .heavy)).foregroundStyle(Self.badgeInk)
                    Spacer()
                }
                if let reason = state.haltReason {
                    Text(reason).font(.system(size: mvFont11, weight: .semibold))
                        .foregroundStyle(Self.badgeInk).fixedSize(horizontal: false, vertical: true)
                }
                Text(state.caveat).font(.system(size: mvFont9))
                    .foregroundStyle(Self.badgeInk.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Palette.dangerSoft, in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous).stroke(DS.Palette.danger, lineWidth: 1.5))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Stop trading. \(state.haltReason ?? ""). \(state.caveat)")
        case .warn:
            let dailyR  = state.dailyRealizedR
            let weekR   = state.weeklyRealizedR
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Approaching your loss limit \u{2014} ease off and size down.")
                        .font(.caption2).foregroundStyle(.secondary)
                    Text(String(format: "Today: %@%.1fR (daily limit 3R) \u{B7} This week: %@%.1fR (weekly limit 6R).",
                                dailyR < 0 ? "\u{2212}" : "+", abs(dailyR), weekR < 0 ? "\u{2212}" : "+", abs(weekR)))
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
            .accessibilityLabel(String(format: "Approaching loss limit. %@ %.1fR today against a 3 R daily limit, and %@ %.1fR this week against a 6 R weekly limit. Ease off and size down.",
                                       dailyR < 0 ? "Down" : "Up", abs(dailyR), weekR < 0 ? "down" : "up", abs(weekR)))
        }
    }

    private var addTradeForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: DS.Space.sm) { draftIdentityFields }
                VStack(alignment: .leading, spacing: DS.Space.sm) { draftIdentityFields }
            }
            if workspaceTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: DS.Space.sm) { draftEntryStopTargetSharesFields }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .bottom, spacing: DS.Space.sm) { draftEntryStopTargetSharesFields }
                    VStack(alignment: .leading, spacing: DS.Space.sm) { draftEntryStopTargetSharesFields }
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: DS.Space.sm) { draftFillFields }
                VStack(alignment: .leading, spacing: DS.Space.sm) { draftFillFields }
            }
            journalField("Note (optional)", text: $draftNote, width: 280)
            if let e = StockSageInput.positiveAmount(draftEntry),
               let st = StockSageInput.positiveAmount(draftStop),
               let tg = StockSageInput.positiveAmount(draftTarget),
               (draftSide == .long ? st < e && tg > e : st > e && tg < e),
               let rr = StockSageRewardRisk.assess(entry: e, stop: st, target: tg) {
                Text(rr.note).font(.system(size: mvFont9))
                    .foregroundStyle(rr.quality == .poor ? DS.Palette.warningSoft : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let tickNote = StockSageTickSize.placeabilityNote(
                symbol: draftSymbol,
                entry: StockSageInput.positiveAmount(draftEntry),
                stop: StockSageInput.positiveAmount(draftStop),
                target: StockSageInput.positiveAmount(draftTarget)) {
                Text("⚠ " + tickNote).font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button { saveDraftTrade() } label: {
                    Text("Save").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 6).background(DS.Palette.accent, in: Capsule())
                }.buttonStyle(LuxPressStyle()).disabled(!draftIsValid)
                if !draftIsValid {
                    Text("Symbol, entry, stop, shares required — protective stop (below entry for Long, above for Short); optional target must be on the profit side.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DS.Palette.surfaceAlt))
    }

    @ViewBuilder private var draftIdentityFields: some View {
        journalField("Symbol", text: $draftSymbol, width: 90)
        VStack(alignment: .leading, spacing: 4) {
            Text("Trade side").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            DSSegmentPicker(cases: Array(TradeRecord.Side.allCases),
                            selection: $draftSide) { $0.rawValue }
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Trade side")
        }
    }

    @ViewBuilder private var draftFillFields: some View {
        journalField("Planned px (opt)", text: $draftPlannedEntry, width: 100, numeric: true,
                     title: "Planned entry (optional)")
            .help("What the plan quoted when you decided to enter. Measures your real execution cost vs. the plan — never changes P&L.")
        journalField("Fill px (opt)", text: $draftEntryFill, width: 100, numeric: true,
                     title: "Actual entry fill (optional)")
            .help("Your actual entry fill price. Measures your real execution cost vs. the plan — never changes P&L.")
    }

    @ViewBuilder private var draftEntryStopTargetSharesFields: some View {
        journalField("Entry", text: $draftEntry, numeric: true)
        journalField("Stop", text: $draftStop, numeric: true)
        journalField("Target", text: $draftTarget, numeric: true)
        journalField("Shares", text: $draftShares, numeric: true)
    }

    private func journalField(_ placeholder: String, text: Binding<String>, width: CGFloat = 70,
                              numeric: Bool = false, title: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title ?? placeholder).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
            TextField(placeholder, text: text)
            .accessibilityIdentifier("journal.field.\(placeholder)")
            .accessibilityLabel(title ?? placeholder)
            .textFieldStyle(.plain).font(.system(size: mvFont12))
            .decimalKeyboardOnIOS(numeric)
            .padding(.horizontal, 8).padding(.vertical, 6)
            #if os(iOS)
            .frame(minWidth: width, maxWidth: .infinity, minHeight: 44)
            #else
            .frame(minWidth: width, maxWidth: width * 1.8)
            #endif
            #if os(macOS)
            .modifier(DSInputSurface())
            #else
            .background(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous).fill(Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous).stroke(DS.Palette.surfaceStroke, lineWidth: 1))
            #endif
        }
    }

    private var draftIsValid: Bool {
        // Parse via StockSageInput.positiveAmount: rejects non-finite (inf/"1e999"), negatives,
        // and zero — the same discipline used by addPositionForm and the close-exit confirm button.
        guard !draftSymbol.trimmingCharacters(in: .whitespaces).isEmpty,
              let e = StockSageInput.positiveAmount(draftEntry),
              let st = StockSageInput.positiveAmount(draftStop),
              StockSageInput.positiveAmount(draftShares) != nil,
              e != st,
              // Stop must be PROTECTIVE, else the recorded R is meaningless.
              (draftSide == .long ? st < e : st > e) else { return false }
        // Target (optional) must be on the PROFIT side — a long with target below entry yields a
        // false "TARGET HIT" alert on any price under entry (engine openActions isLong ? px >= tgt).
        guard StockSageInput.journalTargetIsValid(draftTarget, entry: e, isLong: draftSide == .long) else { return false }
        // Optional realized-cost fields: blank is fine (never fabricated), but a TYPED,
        // unparseable value blocks save rather than silently dropping to nil.
        let plannedEntryOK = draftPlannedEntry.trimmingCharacters(in: .whitespaces).isEmpty
            || StockSageInput.positiveAmount(draftPlannedEntry) != nil
        let entryFillOK = draftEntryFill.trimmingCharacters(in: .whitespaces).isEmpty
            || StockSageInput.positiveAmount(draftEntryFill) != nil
        guard plannedEntryOK, entryFillOK else { return false }
        return true
    }

    private func saveDraftTrade() {
        guard draftIsValid,
              let e = StockSageInput.positiveAmount(draftEntry),
              let st = StockSageInput.positiveAmount(draftStop),
              let sh = StockSageInput.positiveAmount(draftShares) else { return }
        let trimmedNote = draftNote.trimmingCharacters(in: .whitespaces)
        let trade = TradeRecord(symbol: draftSymbol.trimmingCharacters(in: .whitespaces).uppercased(),
                                side: draftSide, entry: e, stop: st, target: StockSageInput.positiveAmount(draftTarget),
                                shares: sh, openedAt: Date(),
                                note: trimmedNote.isEmpty ? nil : trimmedNote, conviction: draftConviction,
                                plannedEntry: StockSageInput.positiveAmount(draftPlannedEntry),
                                entryFill: StockSageInput.positiveAmount(draftEntryFill))
        guard journal.add(trade) else { return }
        draftSymbol = ""; draftEntry = ""; draftStop = ""; draftTarget = ""; draftShares = ""; draftNote = ""
        draftConviction = nil
        draftPlannedEntry = ""; draftEntryFill = ""
        draftSide = .long
        withAnimation(.easeOut(duration: 0.15)) { showAddTrade = false }
    }

    /// Prefill the journal's inline add form from an idea, dismiss the detail
    /// sheet, and jump to the Portfolio section where the form lives. Robust —
    /// the form is inline, so there's no sheet-over-sheet presentation race.
    /// Ideas worth logging as a trade — bullish (Buy/Strong Buy) or bearish
    /// (Sell/Reduce) entries. Hold/Avoid are "stand aside", not trades.
    private func isLoggableIdea(_ action: TradeAdvice.Action) -> Bool {
        switch action {
        case .strongBuy, .buy, .sell, .reduce: return true
        case .hold, .avoid: return false
        }
    }

    private func prefillTradeFromIdea(_ idea: StockSageIdea) {
        let bearish = idea.advice.action == .sell || idea.advice.action == .reduce
        draftSymbol = idea.symbol
        draftEntry = adaptivePrice(idea.price)
        // The advisor fills a SIDE-CORRECT stop/target for shorts too (sell stop ABOVE entry, target
        // BELOW) — prefill them regardless of side so a logged short keeps its defined risk. The
        // .map/?? still blanks the genuine degenerate case (advisor returned nil, e.g. huge ATR).
        draftStop = idea.advice.stopPrice.map { adaptivePrice($0) } ?? ""
        draftTarget = idea.advice.targetPrice.map { adaptivePrice($0) } ?? ""
        draftPlannedEntry = adaptivePrice(idea.price)
        draftShares = ""
        draftNote = "From Rules idea: \(idea.advice.action.rawValue), signal strength \(Int(idea.advice.conviction * 100))/100; not the AI assessment"
        draftConviction = idea.advice.conviction   // recorded on the trade for journal calibration
        draftSide = bearish ? .short : .long   // side follows the idea's direction
        showAddTrade = true
        selectedIdea = nil          // dismiss the detail sheet
        desktopPortfolioPage = .journal
        openSection(.portfolio)     // the journal remains in the records workspace
    }

    private func journalOpenRow(_ trade: TradeRecord) -> some View {
        let mark = currentPrice(trade.symbol)
        let basis = store.journalBasis(trade)
        let comparison = basis.trade
        let pnl = mark.flatMap { px in comparison.map { $0.profit(at: px) } }.flatMap { $0.isFinite ? $0 : nil }
        let r = mark.flatMap { px in comparison.flatMap { $0.rMultiple(at: px) } }.flatMap { $0.isFinite ? $0 : nil }
        let needsCloseReconciliation = basis.needsCloseReconciliation
        // The FULL live verdict for this position (not just the urgent banner) so every open trade
        // shows its next step: hold / near-stop / in-profit / stop-or-target hit.
        let act = StockSageJournal.openActions(comparison.map { [$0] } ?? [], mark: { currentPrice($0) }).first
        // Build the spoken label as a plain String OUTSIDE the ViewBuilder — the multi-clause `+`
        // concatenation was tipping journalOpenRow over the SwiftUI type-checker complexity budget.
        var a11y = "\(trade.side.rawValue) \(trade.symbol), entry \(adaptivePrice(trade.entry))"
        a11y += pnl.map { ", unrealized \(StockSageCurrency.signedAmount($0, symbol: trade.symbol))" } ?? ", P&L unavailable"
        if let r { a11y += String(format: ", %+.2f R", r) }
        if let act { a11y += ", \(act.kind.rawValue): \(act.detail)" }
        if let note = basis.note { a11y += ", \(note)" }
        if needsCloseReconciliation { a11y += ", Closing requires position reconciliation" }
        let identity = VStack(alignment: .leading, spacing: 3) {
            Text("\(trade.symbol) · \(trade.side.rawValue)").font(.headline)
            Text("Entry \(adaptivePrice(trade.entry))").font(.caption).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true)
        let amounts = VStack(alignment: .leading, spacing: 3) {
            if let pnl, let r {
                Text(StockSageCurrency.signedAmount(pnl, symbol: trade.symbol))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(pnl >= 0 ? DS.Palette.successSoft : DS.Palette.dangerSoft)
                Text(String(format: "%+.2fR", r)).font(.caption).foregroundStyle(.secondary)
            } else {
                Text(comparison == nil ? "basis unverified" : "no live px")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.fixedSize(horizontal: false, vertical: true)
        let close = Button {
            // Keep close entry in the original recorded share units.
            closeExitText = basis.allowsMarkPrefill ? mark.map { adaptivePrice($0) } ?? "" : ""
            closePlannedExitText = ""; closeExitFillText = ""
            withAnimation(.easeOut(duration: 0.12)) { closingTradeID = (closingTradeID == trade.id) ? nil : trade.id }
        } label: {
            Text(closingTradeID == trade.id ? "Cancel" : "Close").font(.callout)
                .foregroundStyle(.secondary)
                #if os(iOS)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                #endif
        }.buttonStyle(.plain)
        .accessibilityLabel(closingTradeID == trade.id ? "Cancel closing \(trade.symbol)" : "Close \(trade.symbol) position")
        .accessibilityIdentifier("journal.close.\(trade.id.uuidString)")
        return VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DS.Space.sm) {
                    identity.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: DS.Space.sm)
                    amounts.fixedSize(horizontal: true, vertical: false)
                    close.fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 8) { identity; amounts; close }
            }
            if let note = basis.note {
                Text(note).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            journalNotes(trade)
            // Time-stop: nudge when a position has outlived its planned hold window (the
            // asset-class velocity assumption) — dead money the loss column never shows.
            let planned = StockSageAllocation.assetClass(trade.symbol) == "Crypto" ? cryptoHoldDays : equityHoldDays
            if let timeBasis = StockSageTimeStop.basis(for: trade.symbol), planned.isFinite, (1...365).contains(planned),
               let ts = StockSageTimeStop.suggest(openedAt: trade.openedAt, now: Date(), daysToHold: Int(planned), basis: timeBasis) {
                if ts.shouldExit {
                    Text("⏳ \(ts.rationale)").font(.caption).foregroundStyle(DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Time stop unavailable: market calendar, date or hold assumption is unverified.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let acct = parsedAccount {
                let usdFactor = usdAmount(1, symbol: trade.symbol) ?? 1
                let acctNative = acct / usdFactor
                // GapRisk's TradeSide is a distinct enum from TradeRecord.Side — map across.
                let gapSide: TradeSide = trade.side == .short ? .short : .long
                if let gap = StockSageGapRisk.scenario(side: gapSide, entry: trade.entry, stop: trade.stop,
                                                       shares: trade.shares, gapPct: 0.20, accountEquity: acctNative) {
                    Text("⚠︎ " + gap.verdict)
                        .font(.system(size: mvFont9))
                        .foregroundStyle(gap.exceedsAccount ? DS.Palette.dangerSoft : DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(StockSageGapRisk.caveat)
                        .accessibilityLabel("Gap risk on this held position. " + gap.verdict)
                }
            }
            if let act {
                Text("\(act.kind.rawValue) — \(act.detail)")
                    .font(.system(size: mvFont9, weight: act.isUrgent ? .semibold : .regular))
                    .foregroundStyle(openActionColor(act.kind))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if closingTradeID == trade.id {
                if needsCloseReconciliation {
                    Text("This split-adjusted comparison does not update realized accounting. Closing is withheld until the position is reconciled in its recorded units; the journal has not been changed.")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                } else if comparison == nil {
                    Text("Split basis is unverified. Manually entered close prices must use the original logged share units; verify them with your broker. No feed price is prefilled.")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                }
                journalCloseForm(trade, needsReconciliation: needsCloseReconciliation)
                if !needsCloseReconciliation, let exit = StockSageInput.positiveAmount(closeExitText) {
                    let pnl = trade.profit(at: exit)
                    let rStr = trade.rMultiple(at: exit).map { String(format: " · %+.2fR", $0) } ?? ""
                    Text("Closing here: \(StockSageCurrency.signedAmount(pnl, symbol: trade.symbol))\(rStr)")
                        .font(.system(size: mvFont9, weight: .semibold))
                        .foregroundStyle(pnl >= 0 ? DS.Palette.successSoft : DS.Palette.dangerSoft)
                        .accessibilityLabel("Closing at \(adaptivePrice(exit)) realizes \(StockSageCurrency.signedAmount(pnl, symbol: trade.symbol))"
                            + (trade.rMultiple(at: exit).map { String(format: ", %+.2f R", $0) } ?? ""))
                    if let tickNote = StockSageTickSize.exitPlaceabilityNote(symbol: trade.symbol, exit: exit) {
                        Text("⚠ " + tickNote).font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(a11y)
    }

    @ViewBuilder private func journalCloseForm(_ trade: TradeRecord, needsReconciliation: Bool) -> some View {
        #if os(macOS)
        HStack(alignment: .bottom, spacing: DS.Space.sm) {
            journalCloseFields(trade, needsReconciliation: needsReconciliation)
            Spacer(minLength: 0)
        }
        #else
        if workspaceTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                journalCloseFields(trade, needsReconciliation: needsReconciliation)
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DS.Space.sm) {
                    journalCloseFields(trade, needsReconciliation: needsReconciliation)
                }
                VStack(alignment: .leading, spacing: DS.Space.sm) {
                    journalCloseFields(trade, needsReconciliation: needsReconciliation)
                }
            }
        }
        #endif
    }

    @ViewBuilder private func journalCloseFields(_ trade: TradeRecord, needsReconciliation: Bool) -> some View {
        journalField("Exit px", text: $closeExitText, width: 80, numeric: true, title: "Exit price")
        journalField("Plan px (opt)", text: $closePlannedExitText, width: 100, numeric: true, title: "Planned exit (optional)")
            .help("What the plan quoted when you decided to exit. Measures your real execution cost vs. the plan — never changes P&L.")
        journalField("Fill px (opt)", text: $closeExitFillText, width: 100, numeric: true, title: "Actual fill (optional)")
            .help("Your actual exit fill price. Measures your real execution cost vs. the plan — never changes P&L.")
        Button {
            guard !needsReconciliation, let exit = StockSageInput.positiveAmount(closeExitText) else { return }
            guard journal.close(trade.id, exitPrice: exit,
                                plannedExit: StockSageInput.positiveAmount(closePlannedExitText),
                                exitFill: StockSageInput.positiveAmount(closeExitFillText)) else { return }
            closingTradeID = nil
            closePlannedExitText = ""; closeExitFillText = ""
        } label: {
            Text("Confirm close").font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(Self.badgeInk)
                .padding(.horizontal, 10).padding(.vertical, 5).background(DS.Palette.dangerSoft, in: Capsule())
        }
        .buttonStyle(LuxPressStyle())
        .disabled(!closeIsValid || needsReconciliation)
        .touchHitArea()
        .accessibilityIdentifier("journal.confirmClose")
    }

    /// Confirm-close gate: exit price required + parseable; the two optional realized-cost
    /// fields may be blank but block close if typed-and-unparseable (never silently drop to nil).
    private var closeIsValid: Bool {
        guard StockSageInput.positiveAmount(closeExitText) != nil else { return false }
        let plannedOK = closePlannedExitText.trimmingCharacters(in: .whitespaces).isEmpty
            || StockSageInput.positiveAmount(closePlannedExitText) != nil
        let fillOK = closeExitFillText.trimmingCharacters(in: .whitespaces).isEmpty
            || StockSageInput.positiveAmount(closeExitFillText) != nil
        return plannedOK && fillOK
    }

    /// Color the per-position live verdict by urgency: red stop-hit, amber near-stop, green
    /// target-hit/in-profit, muted holding.
    private func openActionColor(_ kind: OpenAction.Kind) -> Color {
        switch kind {
        case .stopHit:              return DS.Palette.dangerSoft
        case .nearStop:             return DS.Palette.warningSoft
        case .targetHit, .inProfit: return DS.Palette.successSoft
        case .holding:              return .secondary
        }
    }

    private func journalClosedRow(_ trade: TradeRecord) -> some View {
        // Use adaptivePrice for entry/exit so sub-dollar symbols (micro-caps, coins) don't
        // collapse to "0.00→0.00". realizedProfit is Optional by design — show "—" not "+0.00"
        // when a record is missing it (e.g. decoded/edited data without exitPrice).
        let exitStr = trade.exitPrice.map { adaptivePrice($0) } ?? "—"
        let pnlText: String
        let pnlColor: Color
        if let pnl = trade.realizedProfit {
            pnlText = StockSageCurrency.signedAmount(pnl, symbol: trade.symbol)
            pnlColor = pnl >= 0 ? DS.Palette.successSoft : DS.Palette.dangerSoft
        } else {
            pnlText = "—"
            pnlColor = .secondary
        }
        // Per-leg realized slippage — "—" for a nil leg (never fabricate 0), shown only when at
        // least one leg has data.
        let slipLine: String? = {
            guard trade.entrySlippageBps != nil || trade.exitSlippageBps != nil else { return nil }
            let entryStr = trade.entrySlippageBps.map { String(format: "%+.1f bps", $0) } ?? "—"
            let exitStr = trade.exitSlippageBps.map { String(format: "%+.1f bps", $0) } ?? "—"
            return "slip: entry \(entryStr) · exit \(exitStr)"
        }()
        let identity = VStack(alignment: .leading, spacing: 3) {
            Text(trade.symbol).font(.headline)
            Text("Entry \(adaptivePrice(trade.entry)) → Exit \(exitStr)")
                .font(.caption).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true)
        let amounts = VStack(alignment: .leading, spacing: 3) {
            Text(pnlText).font(.callout.weight(.semibold)).foregroundStyle(pnlColor)
            if let r = trade.realizedR {
                Text(String(format: "%+.2fR", r)).font(.caption).foregroundStyle(.secondary)
            }
        }.fixedSize(horizontal: false, vertical: true)
        let remove = Button { pendingJournalDeleteID = trade.id } label: {
            Image(systemName: "trash").font(.callout).foregroundStyle(.secondary)
                #if os(iOS)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                #endif
        }.buttonStyle(.plain)
        .accessibilityLabel("Delete \(trade.symbol) from journal")
        return VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DS.Space.sm) {
                    identity.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: DS.Space.sm)
                    amounts.fixedSize(horizontal: true, vertical: false)
                    remove.fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 8) { identity; amounts; remove }
            }
            if let slipLine {
                Text(slipLine).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            journalNotes(trade)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(trade.symbol), \(adaptivePrice(trade.entry)) to \(exitStr), realized \(pnlText)"
            + (trade.realizedR.map { String(format: ", %+.2f R", $0) } ?? ""))
        .confirmationDialog("Delete this logged trade?",
                            isPresented: Binding(get: { pendingJournalDeleteID == trade.id },
                                                 set: { if !$0 { pendingJournalDeleteID = nil } })) {
            Button("Delete \(trade.symbol)", role: .destructive) { journal.remove(trade.id); pendingJournalDeleteID = nil }
            Button("Cancel", role: .cancel) { pendingJournalDeleteID = nil }
        } message: { Text("Removes it from your realized P&L and edge stats. This can't be undone.") }
    }

    @ViewBuilder private func journalNotes(_ trade: TradeRecord) -> some View {
        if let note = trade.note, !note.isEmpty {
            DisclosureGroup("Notes") {
                Text(note).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .font(.callout)
            .accessibilityIdentifier("journal.notes.\(trade.id.uuidString)")
        }
    }

    // MARK: Kelly position sizer

    private var kellySizerPanel: some View {
        let acct = StockSageInput.positiveAmount(kellyAccount)
        let payoff = StockSageInput.positiveAmount(kellyPayoff)
        let winPct = StockSageInput.percent(kellyWinRate)
        let k: KellyResult? = {
            guard let acct, let payoff, let winPct else { return nil }
            return StockSageKelly.compute(winRate: winPct / 100, payoffRatio: payoff, accountSize: acct)
        }()
        return VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "percent").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Position sizer (Kelly)").font(DS.Typography.titleM).foregroundStyle(.white)
                        .help(StockSageGlossary.kellyHelp)
                    Text("Suggested fraction of capital to ALLOCATE (lose-the-whole-bet Kelly sizing) — NOT the ~1% stop-risk the position sizer uses.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DS.Space.sm) { kellySizerFields }
                VStack(alignment: .leading, spacing: DS.Space.sm) { kellySizerFields }
            }
            if let bt = store.backtest, bt.isSignificant,
               let inp = StockSageKelly.inputs(winRate: bt.winRate, avgWinR: bt.avgWinR, avgLossR: bt.avgLossR) {
                Button {
                    kellyWinRate = String(format: "%.0f", inp.winRate * 100)
                    kellyPayoff = String(format: "%.2f", inp.payoffRatio)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.doc.fill").font(.system(size: mvFont10, weight: .semibold))
                        Text("Use \(store.backtestSymbol ?? "symbol") backtest (\(bt.trades) trades)")
                            .font(.system(size: mvFont10, weight: .semibold))
                    }
                    .foregroundStyle(DS.Palette.accentText)
                }
                .buttonStyle(.plain)
                .help("Fill Win% and Payoff from the backtested win-rate and avg-win÷avg-loss — still a backward-looking estimate.")
            }
            if let ji = journal.kellyInputs {
                Button {
                    kellyWinRate = String(format: "%.0f", ji.winRate * 100)
                    kellyPayoff = String(format: "%.2f", ji.payoffRatio)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "book.closed.fill").font(.system(size: mvFont10, weight: .semibold))
                        Text("Use my journal (\(ji.n) trades)").font(.system(size: mvFont10, weight: .semibold))
                    }
                    .foregroundStyle(DS.Palette.accentText)
                }
                .buttonStyle(.plain)
                .help("Fill Win% and Payoff from your OWN logged trades (≥10 closed, with wins and losses) — your real edge, not a backtest.")
            }
            if let k {
                LazyVGrid(columns: financialMetricColumns, alignment: .leading, spacing: DS.Space.md) {
                    ideaMetric("Full Kelly", String(format: "%.1f%%", k.fullKelly * 100))
                    ideaMetric("Half", String(format: "%.1f%%", k.halfKelly * 100), color: DS.Palette.successSoft)
                    ideaMetric("Suggested", String(format: "%.1f%%", k.suggestedFraction * 100), color: DS.Palette.accentText)
                    ideaMetric("Allocate $", String(format: "%.0f", k.dollarsToAllocate))
                }
                Text(k.note).font(.caption2)
                    // Note color: success only when there is an edge AND half-Kelly fits under the cap.
                    // The "capped for safety" note has fullKelly > 0 but should render as a warning, not success.
                    .foregroundStyle((k.fullKelly > 0 && k.halfKelly < StockSageKelly.maxFraction) ? DS.Palette.successSoft : DS.Palette.warningSoft)
                Text(k.caveat).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                // Honesty floor: nil input (blank, unparseable, "abc", ambiguous comma) renders a
                // hint, never a computed 0/0/0 verdict — matches the account-sizer's nil idiom.
                Text("Enter a valid Win %, Payoff R, and Account $ to see a Kelly suggestion.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .fill(DS.Bezel.cardFill)
                .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    @ViewBuilder private var kellySizerFields: some View {
        kellyField($kellyWinRate, "Win %", width: 56)
        kellyField($kellyPayoff, "Payoff R", width: 64)
        kellyField($kellyAccount, "Account $", width: 92)
        Spacer(minLength: 0)
    }

    private func kellyField(_ text: Binding<String>, _ label: String, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: mvFont9, weight: .semibold)).foregroundStyle(.secondary)
            TextField("", text: text)
                .textFieldStyle(.plain).font(.system(size: mvFont13))
                .frame(minWidth: width, maxWidth: width * 1.8)
                .decimalKeyboardOnIOS()
                .padding(.horizontal, 8).padding(.vertical, 5)
                #if os(macOS)
                .modifier(DSInputSurface())
                #else
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous)
                    .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                #endif
                .accessibilityLabel(label)
        }
    }

    // MARK: Portfolio risk analytics

    private var portfolioAnalyticsPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "chart.pie.fill").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Risk analytics").font(DS.Typography.titleM).foregroundStyle(.white)
                        .help(StockSageGlossary.analyticsHelp)
                    Text("Sharpe · drawdown · VaR · correlation across your holdings.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button { Task { await store.refreshPortfolioAnalytics() } } label: {
                    HStack(spacing: 6) {
                        Group {
                            if store.isLoadingAnalytics { ProgressView().controlSize(.small).tint(.white) }
                            else { Image(systemName: "function").font(.system(size: mvFont11, weight: .semibold)) }
                        }
                        Text(store.isLoadingAnalytics ? "Analyzing…" : "Analyze")
                            .font(.system(size: mvFont11_5, weight: .semibold)).contentTransition(.opacity)
                    }
                    .foregroundStyle(.white).padding(.horizontal, 11).padding(.vertical, 6)
                    .background(DS.Palette.accent, in: Capsule())
                }
                .buttonStyle(LuxPressStyle()).disabled(store.isLoadingAnalytics)
            }
            if let e = store.analyticsError {
                Text(e).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
            }
            if let a = store.analytics {
                // When an error is also present the numbers below are from a previous book — flag them.
                if store.analyticsError != nil {
                    Text("Showing previous analysis — re-run Analyze for updated numbers.")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if store.analyticsWeightsApproximate {
                    Text("⚠︎ Multi-currency book — these stats weight holdings by local-currency value without FX conversion, so the blend is approximate. Single-currency books are exact.")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                LazyVGrid(columns: financialMetricColumns, alignment: .leading, spacing: DS.Space.md) {
                    ideaMetric("Ann. return", String(format: "%+.1f%%", a.annualizedReturn),
                               color: Self.signedMetricColor(positive: a.annualizedReturn >= 0))
                    ideaMetric("Volatility", String(format: "%.1f%%", a.annualizedVolatility))
                    ideaMetric("Sharpe", a.sharpe.map { String(format: "%.2f", $0) } ?? "n/a",
                               color: a.sharpe == nil ? .secondary : Self.signedMetricColor(positive: a.sharpe! >= 0.3, positiveColor: a.sharpe! >= 1 ? DS.Palette.successSoft : .white))
                    ideaMetric("Sortino", a.sortino.map { String(format: "%.2f", $0) } ?? "n/a")
                }
                LazyVGrid(columns: financialMetricColumns, alignment: .leading, spacing: DS.Space.md) {
                    ideaMetric("Max DD", String(format: "−%.1f%%", a.maxDrawdown), color: DS.Palette.dangerSoft)
                    ideaMetric("Calmar", a.calmar.map { String(format: "%.2f", $0) } ?? "n/a")
                    ideaMetric("VaR 95%", String(format: "−%.1f%%", a.valueAtRisk95), color: DS.Palette.dangerSoft)
                    ideaMetric("Avg corr", String(format: "%.2f", a.avgCorrelation))
                    if let beta = store.portfolioBeta {
                        ideaMetric("β vs S&P", String(format: "%.2f", beta),
                                   color: beta > 1.15 ? DS.Palette.warningSoft : (beta < 0 ? DS.Palette.accentText : .white))
                            .help(StockSageGlossary.betaHelp)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("Diversification").font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        Text(String(format: "%.0f / 100", a.diversificationScore)).font(.caption2).foregroundStyle(.white)
                    }
                    convictionMeter(a.diversificationScore / 100,
                                    color: a.diversificationScore >= 60 ? DS.Palette.successSoft
                                         : (a.diversificationScore >= 30 ? DS.Palette.warningSoft : DS.Palette.danger))
                }
                // When analyticsError != nil the snapshot may be from a previous (larger/smaller)
                // book; comparing a.holdingsAnalyzed against the CURRENT portfolio count can
                // produce nonsensical "5 of 2 holdings" copy. Show the snapshot's own counts
                // without referencing the live count in the stale-error case.
                if store.analyticsError != nil {
                    Text("\(a.observations) days · \(a.holdingsAnalyzed) holdings (previous analysis) · \(a.caveat)")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    let excludedCount = max(0, a.holdingsAttempted - a.holdingsAnalyzed)
                    Text("\(a.observations) days · \(a.holdingsAnalyzed) of \(a.holdingsAttempted) holdings\(excludedCount > 0 ? " — \(excludedCount) had no history and are excluded" : "")\(!store.analyticsMatches(positions: portfolio.positions) ? " · book changed since this analysis — re-run Analyze" : "") · \(a.caveat)")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .fill(DS.Bezel.cardFill)
                .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    // MARK: Heatmap


    private var heatmap: some View {
        #if os(macOS)
        let tileWidth: CGFloat = 120 * mvFont13 / 13
        let tileHeight: CGFloat = 92 * mvFont13 / 13
        #else
        let tileWidth: CGFloat = 96 * mvFont13 / 13
        let tileHeight: CGFloat = 66 * mvFont13 / 13
        #endif
        return VStack(alignment: .leading, spacing: 16) {
            if store.symbols.isEmpty {
                emptyState
                    .transition(.opacity)
            } else {
                #if os(macOS)
                HStack(spacing: 18) {
                    Text("\(store.symbols.count) instruments").foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Label("Loss", systemImage: "square.fill").foregroundStyle(DS.Palette.dangerSoft)
                    Label("Neutral", systemImage: "square.fill").foregroundStyle(.secondary)
                    Label("Gain", systemImage: "square.fill").foregroundStyle(DS.Palette.successSoft)
                }
                .font(.callout)
                Text("Change versus the verified previous close. Clock markers identify stale observations; missing bases stay neutral.")
                    .font(.caption).foregroundStyle(.secondary)
                #endif
                LazyVGrid(columns: [GridItem(.adaptive(minimum: tileWidth), spacing: 8)], spacing: 8) {
                    ForEach(store.symbols) { sym in
                        let verifiedChange = sym.sessionChangePercent
                        let change = verifiedChange ?? 0
                        let heatHovered = hoveredHeatID == sym.id
                        // Per-row freshness: a days-old weekend/holiday close (or a stale crypto
                        // feed) is dimmed + clock-flagged so it isn't read as a live price.
                        let stale = sym.isStale(asOf: displayDate)
                        // A brand-new listing has no real previousClose — Yahoo's flat placeholder
                        // reads as a genuine 0% "hold" without this; show "unevaluated," not "flat."
                        let isNew = store.newListings.contains(sym.symbol.uppercased())
                        VStack(spacing: 3) {
                            Text(sym.symbol)
                                #if os(macOS)
                                .font(.system(size: 14, weight: .semibold))
                                #else
                                .font(.system(size: mvFont13, weight: .bold, design: .rounded))
                                #endif
                                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                            Text(isNew ? "N/A (new)" : verifiedChange.map { String(format: "%+.1f%%", $0) } ?? "Basis pending")
                                #if os(macOS)
                                .font(.system(size: verifiedChange == nil || isNew ? mvFont12 : mvFont20, weight: .medium)).monospacedDigit()
                                #else
                                .font(.system(size: mvFont11, weight: .semibold))
                                #endif
                                .foregroundStyle(.white.opacity(0.92))
                                .contentTransition(.numericText())
                                .animation(.easeOut(duration: 0.18), value: change)
                            #if os(macOS)
                            if let name = StockSageTadawulNames.name(for: sym.symbol) {
                                Text(name.english).font(.caption).foregroundStyle(.white.opacity(0.86))
                                    .lineLimit(1).padding(.horizontal, 4)
                                    .help(StockSageTadawulNames.displayLine(for: sym.symbol) ?? name.english)
                            }
                            #endif
                        }
                        // Legibility on saturated tiles: white on a strong green/red is
                        // borderline — a subtle dark shadow lifts the text on any shade.
                        .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity).frame(minHeight: tileHeight)
                        .background(isNew || verifiedChange == nil ? Color.white.opacity(0.10) : heatColor(change),
                                   in: RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous))
                        .overlay(alignment: .topTrailing) {
                            if stale {
                                Image(systemName: "clock.fill")
                                    .font(.system(size: mvFont8)).foregroundStyle(.white.opacity(0.95))
                                    .padding(3)
                            }
                        }
                        .overlay(RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous)
                            .stroke(Color.white.opacity(heatHovered ? 0.22 : 0.08), lineWidth: 1))
                        .opacity(stale ? 0.85 : 1)   // visually recede a stale row (AA floor)
                        #if os(iOS)
                        .scaleEffect(heatHovered ? 1.04 : 1.0)
                        #endif
                        .animation(DS.Motion.press, value: heatHovered)
                        .onHover { over in
                            withAnimation(DS.Motion.press) {
                                if over { hoveredHeatID = sym.id }
                                else if hoveredHeatID == sym.id { hoveredHeatID = nil }
                            }
                        }
                        .help(isNew
                              ? "\(sym.market) — newly listed, no prior close to compare against yet; not a real 0% move."
                              : (stale
                              ? "\(sym.market) — STALE: last quote \(Self.staleQuoteAge(sym.latest)); market likely closed, not a live price."
                              : sym.market))
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(sym.symbol), \(Self.sessionChangeAccessibilitySummary(verifiedChange, isNew: isNew))\(stale ? ", stale quote — market likely closed" : "")")
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                    }
                }
                // .contain (not .combine) so each tile's own accessibilityLabel above survives.
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Market heatmap, \(store.symbols.count) symbols by price change")
                .animation(DS.Motion.smooth, value: store.symbols.count)
                .transition(.opacity)
            }
        }
        .animation(DS.Motion.smooth, value: store.symbols.isEmpty)
    }

    /// Tile color: green-to-red by change magnitude (gain → green, loss → red,
    /// flat → neutral). Opacity scales with the move so a big swing reads hotter.
    private func heatColor(_ change: Double) -> Color {
        if change > 0.05 { return DS.Palette.success.opacity(min(0.28 + change / 18, 0.85)) }
        if change < -0.05 { return DS.Palette.danger.opacity(min(0.28 + abs(change) / 18, 0.85)) }
        return Color.white.opacity(0.10)
    }

    // MARK: Signals

    private func signalListView(watchlistOnly: Bool) -> some View {
        let displayed: [StockSageSymbol] = watchlistOnly
            ? store.watchlistSymbols
            : store.symbols
        // Stop/target for the row come from the ADVISOR (ideas board), never from
        // StockSageSignalEngine — that engine is a |Δ%| threshold map with no stop/target
        // concept, so deriving one from it would fabricate a risk level. Built ONCE here as a
        // dictionary: `ideas` spans the whole universe, and a per-row `.first(where:)` would
        // make the list O(n²).
        let ideaBySymbol = Dictionary(store.ideas.map { ($0.symbol.uppercased(), $0) },
                                      uniquingKeysWith: { first, _ in first })
        return VStack(alignment: .leading, spacing: 16) {
            addSymbolBar
            if let error = store.watchlistPersistenceError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("watchlist.persistenceError")
            }
            if !watchlistOnly && store.symbols.isEmpty {
                emptyState
                    .transition(.opacity)
            } else if watchlistOnly && displayed.isEmpty {
                Text(store.watchlistPersistenceError == nil
                     ? "Your watchlist is empty — add a ticker above or in Browse."
                     : "The saved watchlist is unavailable. Resolve the storage error above before editing it.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, DS.Space.sm)
                    .transition(.opacity)
            } else {
                let listingControls = workspaceTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout())
                listingControls {
                    Text("\(displayed.count) instrument\(displayed.count == 1 ? "" : "s")").font(.callout).foregroundStyle(.secondary)
                    if !workspaceTypeSize.isAccessibilitySize { Spacer() }
                    Menu {
                        ForEach(MarketSort.allCases) { s in
                            Button { sort = s } label: {
                                Label(s.title, systemImage: sort == s ? "checkmark" : "")
                            }
                        }
                    } label: {
                        Label("Sort: \(sort.title)", systemImage: "arrow.up.arrow.down")
                            .font(.caption).foregroundStyle(DS.Palette.accentText)
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    .accessibilityLabel("Sort listings")
                }
                #if os(macOS)
                HStack(spacing: 10) {
                    Text("Instrument and context").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Last observed").frame(width: 132, alignment: .trailing)
                    Text("Rules signal").frame(width: 154, alignment: .trailing)
                    Color.clear.frame(width: 22, height: 0)
                }
                .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.top, 4)
                Divider()
                LazyVStack(spacing: 0) {
                    ForEach(sort.apply(displayed), id: \.symbol) { signalCard($0, idea: ideaBySymbol[$0.symbol.uppercased()]) }
                }
                #else
                Divider()
                LazyVStack(spacing: 0) {
                    ForEach(sort.apply(displayed), id: \.symbol) { signalCard($0, idea: ideaBySymbol[$0.symbol.uppercased()]) }
                }
                #endif
            }
        }
        // Same guard as the ideas board: quotes stream in during a refresh, so animating on
        // every count change put the watchlist/All list into continuous re-layout too. The
        // animation still plays when the USER adds or removes a symbol.
        .animation(store.isRefreshing ? nil : DS.Motion.smooth, value: displayed.count)
    }

    private var addSymbolBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "magnifyingglass").font(.system(size: mvFont12)).foregroundStyle(.secondary)
                TextField("Add a ticker — RKLB · AAPL · 2222.SR", text: $newWatchSymbol)
                    .textFieldStyle(.plain).font(.system(size: mvFont13))
                    #if os(iOS)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
                    #endif
                    .onSubmit { Task { await addWatchSymbol() } }
                    .accessibilityLabel("Ticker to add to watchlist")
                if store.isAddingSymbol {
                    ProgressView().controlSize(.small).tint(DS.Palette.accent)
                } else {
                    Button { Task { await addWatchSymbol() } } label: {
                        #if os(macOS)
                        Label("Add ticker", systemImage: "plus")
                        #else
                        Image(systemName: "plus").font(.headline).frame(minWidth: 44, minHeight: 44)
                        #endif
                    }
                    #if os(macOS)
                    .buttonStyle(.bordered).controlSize(.regular)
                    #else
                    .buttonStyle(LuxPressStyle())
                    #endif
                    .disabled(newWatchSymbol.trimmingCharacters(in: .whitespaces).isEmpty)
                    .help("Save a catalog ticker to your watchlist; validate other tickers with a quote")
                    .accessibilityLabel("Add ticker to watchlist")
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            #if os(macOS)
            .modifier(DSInputSurface())
            #else
            .background(Color.white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous)
                .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
            #endif

            // Catalog autocomplete — search the full directory (incl. names not yet on
            // the board) and one-tap add. Hidden once the query already matches a tracked row.
            let q = newWatchSymbol.trimmingCharacters(in: .whitespaces)
            let suggestions: [StockSageSymbol] = q.isEmpty ? [] :
                StockSageUniverse.search(q, limit: 6).filter { sug in
                    !store.isWatchlisted(sug.symbol)
                }
            if !suggestions.isEmpty {
                VStack(spacing: 0) {
                    ForEach(suggestions) { sug in
                        Button {
                            newWatchSymbol = sug.symbol
                            Task { await addWatchSymbol() }
                        } label: {
                            HStack(spacing: DS.Space.sm) {
                                Text(sug.symbol).font(.system(size: mvFont12, weight: .semibold)).foregroundStyle(.white)
                                    .frame(minWidth: 64, alignment: .leading)
                                Text(sug.market).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: "plus.circle").font(.system(size: mvFont12)).foregroundStyle(DS.Palette.accentText)
                            }
                            .padding(.vertical, 5).padding(.horizontal, 8).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Add \(sug.symbol), \(sug.market)")
                    }
                }
                .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous)
                    .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
            }
            if let err = watchlistAddError {
                // Local error — set only by addWatchSymbol(), never by browse-sheet adds.
                Text(err).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
            Button { showBrowseMarkets = true } label: {
                Label("Browse all \(StockSageUniverse.catalog.count) tickers", systemImage: "square.grid.2x2")
                    #if os(macOS)
                    .font(.callout).foregroundStyle(.secondary)
                    #else
                    .font(.callout).foregroundStyle(DS.Palette.accentText).frame(minHeight: 44)
                    #endif
            }
            .buttonStyle(.plain)
            .help("Browse the full searchable directory by region & asset class; tap + to add to your watchlist.")
        }
        .animation(DS.Motion.smooth, value: watchlistAddError)
        // Clear the watchlist error when the browse sheet opens or closes so errors from one
        // surface never bleed into the other (fixes direction (b): browse-sheet fail → watchlist).
        .onChange(of: showBrowseMarkets) { watchlistAddError = nil }
        .sheet(isPresented: $showBrowseMarkets) {
            BrowseMarketsView(store: store)
                #if os(iOS)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                #endif
        }
    }

    private func addWatchSymbol() async {
        watchlistAddError = nil
        let submitted = newWatchSymbol
        watchlistAddError = await store.addSymbol(submitted)
        if watchlistAddError == nil && newWatchSymbol == submitted { newWatchSymbol = "" }
    }

    private func signalCard(_ sym: StockSageSymbol, idea: StockSageIdea? = nil) -> some View {
        let detailSpacing: CGFloat = 4
        let signal = StockSageSignalEngine.generateSignal(for: sym)
        let verifiedChange = sym.sessionChangePercent
        let change = verifiedChange ?? 0
        // A 0.00% day is FLAT, not a green gain — match the ±0.05% neutral band heatColor/sparkColor
        // already use, so the same field never reads as an up-move here and neutral elsewhere.
        let flat = abs(change) <= 0.05
        let up = change > 0
        let isNew = store.newListings.contains(sym.symbol.uppercased())
        let hovered = hoveredSignalID == sym.symbol
        // Per-row freshness: a stale (weekend/holiday or stale-feed) quote is dimmed + clock-flagged so
        // its Buy/Sell + strength% isn't acted on as a live signal — matching the heatmap's treatment.
        let stale = sym.isStale(asOf: displayDate)
        let source = sym.latest == nil ? "Quote unavailable" : Self.sourceTagLabel(isSampleData: store.isSampleData, loadedFromCache: store.loadedFromCache,
            priceAsOf: sym.latest?.marketTime, now: displayDate, priceSource: sym.latest?.priceSource, symbol: sym.symbol)
        let identity = VStack(alignment: .leading, spacing: detailSpacing) {
                HStack(spacing: DS.Space.xs) {
                    Text(sym.symbol)
                        #if os(macOS)
                        .font(.system(size: 16, weight: .semibold))
                        #else
                        .font(.headline)
                        #endif
                        .foregroundStyle(.white)
                    if stale {
                        Image(systemName: "clock.fill").font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft)
                    }
                }
                #if os(macOS)
                Text([stale ? "\(sym.market) · stale" : sym.market, source]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                #else
                Text(stale ? "\(sym.market) · stale" : sym.market)
                    .font(.callout).foregroundStyle(.secondary)
                if let source {
                    Text(source).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                #endif
                // Target/stop for this row come from the ADVISOR's plan (ideas board), never from
                // StockSageSignalEngine — that engine maps |Δ%| to a recommendation and has no
                // stop/target concept, so deriving a risk level from it would fabricate one.
                // Each leg renders ONLY when the advisor resolved it: stopPrice/targetPrice are
                // Optional precisely because a short history yields no ATR stop, and the honesty
                // floor shows nothing rather than a guess. A symbol with no idea yet (board not
                // scanned, or an Index — buildIdeas skips that class) renders exactly as before.
                if let advice = idea?.advice, advice.stopPrice != nil || advice.targetPrice != nil {
                    HStack(spacing: DS.Space.xs) {
                        if let target = advice.targetPrice {
                            Text("Target \(adaptivePrice(target))")
                                .font(.system(size: mvFont10, weight: .medium))
                                .foregroundStyle(DS.Palette.successSoft)
                                .accessibilityLabel("Target \(adaptivePrice(target))")
                        }
                        if let stop = advice.stopPrice {
                            Text("Stop \(adaptivePrice(stop))")
                                .font(.system(size: mvFont10, weight: .medium))
                                .foregroundStyle(DS.Palette.dangerSoft)
                                .accessibilityLabel("Stop \(adaptivePrice(stop))")
                        }
                    }
                    .help("Advisor target and stop from the last ideas scan, fixed against the quote at that time — they drift as the market moves. A plan, not a prediction.")
                    Text(idea?.generatedAt.map {
                        "Rules scenario · calculated \($0.formatted(date: .abbreviated, time: .shortened)). Levels retain the original scan basis."
                    } ?? "Rules scenario · original calculation time unavailable. Levels have not been refreshed with this quote.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let reason = signal?.reason, !reason.isEmpty {
                    Text(reason)
                        #if os(macOS)
                        .font(.callout)
                        #else
                        .font(.system(size: fontCaveat))
                        #endif
                        .foregroundStyle(.secondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        let price = VStack(alignment: .trailing, spacing: detailSpacing) {
                if let p = sym.latest?.price {
                    Text(adaptivePrice(p))
                        #if os(macOS)
                        .font(.system(size: 17, weight: .semibold))
                        #else
                        .font(.title3.weight(.semibold))
                        #endif
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.18), value: p)
                        .priceFlash(p)
                }
                HStack(spacing: 3) {
                    if !isNew && verifiedChange != nil {
                        Image(systemName: flat ? "minus" : (up ? "arrow.up.right" : "arrow.down.right")).font(.system(size: mvFont9, weight: .bold))
                            .contentTransition(.symbolEffect(.replace))
                            .animation(DS.Motion.smooth, value: up)
                    }
                    Text(sym.latest == nil ? "—" : isNew ? "N/A (new)" : verifiedChange.map { String(format: "%+.2f%%", $0) } ?? "Previous close pending")
                        .font(.system(size: mvFont12, weight: .medium))
                        .contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.18), value: change)
                        // Keyed on the same price the neighboring price Text flashes on — the
                        // change% moves in lockstep with price, so one direction serves both.
                        .priceFlash(sym.latest?.price)
                }
                .foregroundStyle(isNew ? Color.secondary : (flat ? Color.secondary : Self.signedMetricColor(positive: up)))
            }
            .monospacedDigit()
            #if os(macOS)
            .frame(width: 132, alignment: .trailing)
            #endif
        let recommendation = Group {
            if let signal {
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Rules: " + signal.recommendation.rawValue)
                        #if os(macOS)
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(recColor(signal.recommendation))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(recColor(signal.recommendation).opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                        #else
                        .font(.caption.weight(.semibold)).foregroundStyle(recColor(signal.recommendation))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(recColor(signal.recommendation).opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                        #endif
                    // "Strength %" only makes sense for an actual buy/sell signal —
                    // SignalEngine hardcodes 0.65 for hold ("price consolidating"),
                    // which would read as "65% strength of doing nothing." Hide it.
                    if signal.recommendation != .hold {
                        Text("strength \(Self.ordinalStrengthLabel(signal.confidence))")
                            .font(.caption2).foregroundStyle(.secondary)
                            .help("Rules-agreement level 1-5 (how many of the engine's rules align) — NOT a win probability. Shown as a level because the underlying score has no finer resolution than this.")
                    }
                }
                #if os(macOS)
                .frame(width: 154, alignment: .trailing)
                #endif
            } else {
                #if os(macOS)
                Text("Not evaluated").font(.caption).foregroundStyle(.secondary)
                    .frame(width: 154, alignment: .trailing)
                #endif
            }
        }
            #if os(iOS)
            let showRemove = store.isWatchlisted(sym.symbol)
            #else
            let showRemove = store.isWatchlisted(sym.symbol) && hovered
            #endif
        let remove = ZStack {
            if showRemove {
                Button { withAnimation(DS.Motion.smooth) { store.removeSymbol(sym.symbol) } } label: {
                    Image(systemName: "trash").font(.system(size: mvFont12)).foregroundStyle(DS.Palette.danger)
                }
                .buttonStyle(.plain).touchHitArea()
                .help("Remove from watchlist")
                .accessibilityLabel("Remove \(sym.symbol) from watchlist")
                .transition(.opacity)
            }
            }
            #if os(macOS)
            .frame(width: 22)
            #endif
        return Group {
            #if os(macOS)
            HStack(spacing: DS.Space.sm) { identity; price; recommendation; remove }
                .padding(.horizontal, 16)
            #else
            VStack(alignment: .leading, spacing: 12) {
                let rowLayout = workspaceTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                rowLayout { identity; price }
                HStack { recommendation; Spacer(minLength: 12); remove }
            }
            #endif
        }
        .padding(.vertical, 10)
        .background(hovered ? DS.Palette.surfaceAlt : Color.clear)
        .overlay(alignment: .bottom) {
            #if os(macOS)
            Divider().padding(.horizontal, 16)
            #else
            Divider()
            #endif
        }
        .opacity(stale ? 0.85 : 1)   // visually recede a stale row (AA floor) — not a live, actionable signal
        .animation(DS.Motion.smooth, value: hovered)
        .contentShape(Rectangle())
        .onHover { over in
            withAnimation(DS.Motion.smooth) {
                if over { hoveredSignalID = sym.symbol }
                else if hoveredSignalID == sym.symbol { hoveredSignalID = nil }
            }
        }
        .help({
            var h = stale
                ? "STALE: last quote \(Self.staleQuoteAge(sym.latest)) — market likely closed, not a live price. \(signal?.reason ?? "")"
                : (signal?.reason ?? "")
            if isNew { h = "Newly listed — no prior close to compare against yet. " + h }
            return h
        }())
        .contextMenu {
            if store.isWatchlisted(sym.symbol) {
                Button(role: .destructive) { store.removeSymbol(sym.symbol) } label: {
                    Label("Remove “\(sym.symbol)” from watchlist", systemImage: "trash")
                }
            }
        }
        .accessibilityElement(children: .combine)
        // Speak the same strength scale and visibility conditions as the card.
        .accessibilityLabel("\(sym.symbol), \(sym.market), \(sym.latest.map { adaptivePrice($0.price) } ?? "no price")\(source.map { ", \($0)" } ?? ""), \(Self.sessionChangeAccessibilitySummary(verifiedChange, isNew: isNew)), \(Self.signalAccessibilitySummary(signal))\(stale ? ", stale quote — market likely closed" : "")")
    }

    private func recColor(_ r: StockSageRecommendation) -> Color {
        switch r {
        case .strongBuy, .buy:   return DS.Palette.successSoft
        case .hold:              return DS.Palette.warningSoft
        case .sell, .strongSell: return DS.Palette.dangerSoft
        }
    }

    /// Badge text colour for legibility — every badge is now a light pastel fill
    /// (successSoft/warningSoft/dangerSoft), so dark ink reads on all of them (correcting the
    /// prior "white still reads on the darker red sell badge" claim, which measured 3.41:1, not
    /// AA-passing).
    private func recTextColor(_ r: StockSageRecommendation) -> Color {
        Color(white: 0.06)   // darker ink → AA contrast on bright pastels
    }

    // MARK: Briefing

    private var briefingSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Daily briefing").font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            // This target computes a rules summary, not model prose. Always use the current
            // symbols and observations; an old generated string can outlive its quotes.
            Text(StockSageBriefingService.deterministicSummary(for: store.symbols,
                                                              compact: !desktopBriefingExpanded))
                .font(.callout).foregroundStyle(DS.Palette.textSecondary)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Button(desktopBriefingExpanded ? "Show summary" : "Show all named moves") {
                desktopBriefingExpanded.toggle()
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("desktop.briefing.expand")
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Bezel.cardFill, in: RoundedRectangle(cornerRadius: DS.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }


    /// The SAME projected board as the Ideas tab (`displayedIdeas`: sort/filter/search applied),
    /// viewed by what could move each idea next. Read `displayedIdeas` exactly once here — it
    /// re-projects on every access. Tapping a card opens the existing detail sheet via `selectedIdea`.
    private var catalystsSection: some View {
        CatalystsSection(ideas: displayedIdeas, store: store, onSelect: { selectedIdea = $0 },
            ideasFilterMessage: ideasEmptyMessage, onOpenIdeas: { openSection(.ideas) })
    }

    // MARK: Ideas (the advisor across the universe)

    private var ideaFilterMenus: some View {
        HStack(spacing: DS.Space.sm) {
            Menu {
                ForEach(IdeaSort.pickerCases, id: \.self) { s in
                    Button { ideaSort = s } label: { Label(s.label, systemImage: ideaSort == s ? "checkmark" : "") }
                }
            } label: {
                Label("Rules sort: \(ideaSort.label)", systemImage: "arrow.up.arrow.down")
                    .font(.system(size: mvFont10)).foregroundStyle(DS.Palette.accentText)
            }
            .menuStyle(.borderlessButton).fixedSize()
            .accessibilityLabel("Sort ideas")
            Menu {
                ForEach(IdeaFilter.allCases) { f in
                    Button { ideaFilter = f } label: { Label("Rules: " + f.rawValue, systemImage: ideaFilter == f ? "checkmark" : "") }
                }
            } label: {
                Label(ideaFilter == .all ? "Rules filter" : "Rules: " + ideaFilter.rawValue, systemImage: "line.3.horizontal.decrease.circle")
                    .font(.system(size: mvFont10)).foregroundStyle(ideaFilter == .all ? .secondary : DS.Palette.accentText)
            }
            .menuStyle(.borderlessButton).fixedSize()
            .accessibilityLabel("Filter ideas by rules action, not AI assessment")
            Menu {
                ForEach([0.0, 0.5, 0.6, 0.7, 0.8], id: \.self) { v in
                    Button { ideaMinConv = v } label: {
                        Label(v == 0 ? "Any signal strength" : "≥ \(Int(v * 100))%",
                              systemImage: ideaMinConv == v ? "checkmark" : "")
                    }
                }
            } label: {
                Label(ideaMinConv == 0 ? "Signal strength" : "≥ \(Int(ideaMinConv * 100))%", systemImage: "speedometer")
                    .font(.system(size: mvFont10)).foregroundStyle(ideaMinConv == 0 ? .secondary : DS.Palette.accentText)
            }
            .menuStyle(.borderlessButton).fixedSize()
            .accessibilityLabel("Minimum signal-strength filter")
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var ideaSearchField: some View {
        HStack(spacing: DS.Space.xs) {
            Image(systemName: "magnifyingglass").font(.system(size: mvFont10)).foregroundStyle(.secondary)
            TextField("Search ideas", text: $ideaSearch).textFieldStyle(.plain).font(.system(size: mvFont11))
                #if os(iOS)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                #endif
            if !ideaSearch.isEmpty {
                Button { ideaSearch = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: mvFont10)).foregroundStyle(.secondary)
                }.buttonStyle(.plain).touchHitArea()
                    .accessibilityLabel("Clear idea search").help("Clear search")
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        #if os(macOS)
        .modifier(DSInputSurface(cornerRadius: DS.Radius.field))
        #else
        .background(.white.opacity(0.06), in: Capsule())
        #endif
        .accessibilityLabel("Search ideas by symbol")
        .frame(maxWidth: .infinity)
    }

    private var ideasSection: some View {
        let shown = displayedIdeas
        return VStack(alignment: .leading, spacing: DS.Space.sm) {
            ideasHeader(shown)
            bestOpportunityCard
            if store.ideas.isEmpty {
                Text(store.isLoadingIdeas
                     ? "Analyzing every market on 1-year price history…"
                     : "Tap “Find ideas” to scan every market and rank the strongest rules-based setups.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 22)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            } else {
                #if os(macOS)
                HStack(spacing: DS.Space.sm) {
                    ideaFilterMenus.modifier(HScrollStrip())
                    ideaSearchField.frame(minWidth: 160, maxWidth: 220)
                }
                #else
                VStack(alignment: .leading, spacing: DS.Space.sm) {
                    ideaSearchField
                    ideaFilterMenus.modifier(HScrollStrip())
                }
                #endif
                if shown.isEmpty {
                    Text(ideasEmptyMessage)
                        .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 12)
                } else {
                    ideasSummaryStrip(shown)
                    // PERF-2/4: one O(trades)/O(positions) pass for the whole board instead of
                    // one per card — StockSageJournal.history(for:in:)/StockSagePortfolio.holding(for:in:)
                    // stay the semantic source of truth; these are the batch-lookup counterparts.
                    let historyBySymbol = StockSageJournal.historyBySymbol(in: journal.trades)
                    let holdingsBySymbol = StockSagePortfolio.holdingBySymbol(in: portfolio.positions)
                    LazyVStack(spacing: DS.Space.sm) {
                        ForEach(shown) { ideaCard($0, holdingsBySymbol: holdingsBySymbol, historyBySymbol: historyBySymbol) }
                    }
                    .transition(.opacity)
                }
            }
            Divider().padding(.top, 12)
            DisclosureGroup("Planning tools · allocation, fast lane and today's actions") {
                VStack(alignment: .leading, spacing: 16) {
                    erasedOnIOS(capitalAllocationCard)
                    erasedOnIOS(fastLaneStrip)
                    erasedOnIOS(todaysActionsCard)
                    erasedOnIOS(alertsPanel)
                }.padding(.top, 14)
            }
            .font(.callout).padding(.vertical, 8)
            DisclosureGroup("Backtests and strategy diagnostics") {
                VStack(alignment: .leading, spacing: 16) {
                    erasedOnIOS(strategyBacktestPanel)
                    erasedOnIOS(backtestPanel)
                }.padding(.top, 14)
            }
            .font(.callout).padding(.bottom, 16)
        }
        .animation(store.isLoadingIdeas ? nil : DS.Motion.smooth, value: store.ideas.count)
    }

    /// At-a-glance overview of the shown ideas: count, action breakdown (tap to filter),
    /// avg conviction and avg reward:risk. Counts reflect the current sort/filter/search.
    @ViewBuilder private func ideasSummaryStrip(_ ideas: [StockSageIdea]) -> some View {
        let strong = ideas.filter { $0.advice.action == .strongBuy }.count
        // buy FAMILY (matches the .buys filter this chip triggers: strong buy + buy)
        let buys = ideas.filter { $0.advice.action == .strongBuy || $0.advice.action == .buy }.count
        let sells = ideas.filter { $0.advice.action == .sell || $0.advice.action == .reduce }.count
        let avgConv = ideas.isEmpty ? 0 : ideas.map(\.advice.conviction).reduce(0, +) / Double(ideas.count)
        let rrs = ideas.map(rewardRisk).filter { $0 > 0 }
        let avgRR = rrs.isEmpty ? 0 : rrs.reduce(0, +) / Double(rrs.count)
        HStack(spacing: DS.Space.sm) {
            summaryChip("\(ideas.count)", "shown", .white) { ideaFilter = .all; ideaMinConv = 0; ideaSearch = "" }
            if strong > 0 { summaryChip("\(strong)", "rules strong buy", DS.Palette.successSoft) { ideaFilter = .strongBuy } }
            if buys > 0 { summaryChip("\(buys)", "rules buys", .white) { ideaFilter = .buys } }
            if sells > 0 { summaryChip("\(sells)", "rules sells", DS.Palette.warningSoft) { ideaFilter = .sells } }
            // T9 (rotation-3 triage): "avg conv" read as an average PROBABILITY of winning —
            // it's the average rules-based signal score (F08 vocabulary), same idiom as the
            // idea card's own "Signal strength — a rules-based score, not a probability." .help.
            summaryChip("\(Int((avgConv * 100).rounded()))%", "avg signal", help: "Average signal strength across the shown ideas — a rules-based score, not a probability.")
            if avgRR > 0 { summaryChip(String(format: "%.1f", avgRR), "avg R:R") }
            // Non-interactive sort-mode chip so the user always knows why
            // the board is ordered as it is, even after scrolling past the sort/filter strip.
            summaryChip("↕", ideaSort.label.lowercased() + " sort")
            Spacer(minLength: 0)
        }
        // Keep filter labels intact on iPhone and compact Mac windows.
        .fixedSize(horizontal: true, vertical: false)
        .modifier(HScrollStrip())
    }

    /// Reuses the same naturally-sized strip on both platforms.
    private struct HScrollStrip: ViewModifier {
        func body(content: Content) -> some View {
            #if os(macOS)
            ScrollView(.horizontal) { content }
            #else
            ScrollView(.horizontal, showsIndicators: true) { content }
                .scrollIndicatorsFlash(onAppear: true)
            #endif
        }
    }

    @ViewBuilder
    private func summaryChip(_ value: String, _ label: String, _ valueColor: Color = .white,
                             help: String? = nil, action: (() -> Void)? = nil) -> some View {
        let chip = HStack(spacing: DS.Space.xs) {
            Text(value).font(.system(size: mvFont11, weight: .bold)).foregroundStyle(valueColor)
                .lineLimit(1).fixedSize()    
            Text(label).font(.system(size: mvFont10)).foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(DS.Palette.surface, in: Capsule())
        if let action {
            Button(action: action) { chip }.buttonStyle(.plain).help("Filter to \(label)")
        } else if let help {
            // T9 (rotation-3 triage): non-interactive chips get an optional .help — a hover
            // explanation for a number that isn't a tap target, e.g. "avg signal"'s
            // rules-based-not-a-probability caveat. nil (every other call site) ⇒ no .help
            // modifier at all, byte-unchanged from before.
            chip.help(help)
        } else {
            chip
        }
    }

    private func earningsWarningRow(_ ep: EarningsProximity) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "calendar.badge.exclamationmark").font(.system(size: mvFont11))
                .foregroundStyle(ep.severity == .imminent ? DS.Palette.dangerSoft : DS.Palette.warningSoft)
            Text(ep.note).font(.caption2).accessibilityLabel("Earnings risk: \(ep.note)")
                .foregroundStyle(ep.severity == .imminent ? DS.Palette.dangerSoft : DS.Palette.warningSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var displayedIdeas: [StockSageIdea] {
        StockSageIdeaProjection.displayed(store.ideas, sort: ideaSort, filter: ideaFilter,
                                          minConviction: ideaMinConv, search: ideaSearch,
                                          regime: store.regime, earnings: store.earnings,
                                          liquidity: store.liquidity, seasonality: store.seasonality,
                                          holds: velocityHolds, calibration: store.convictionCalibration)
    }

    /// Why the filtered ideas list is empty — names the active constraint so the user knows what to relax.
    private var ideasEmptyMessage: String {
        Self.ideasEmptyMessage(search: ideaSearch, minConviction: ideaMinConv,
            filter: ideaFilter, sourceIsEmpty: store.ideas.isEmpty)
    }

    nonisolated static func ideasEmptyMessage(search: String, minConviction: Double,
        filter: StockSageIdeaProjection.Filter, sourceIsEmpty: Bool) -> String {
        if !search.trimmingCharacters(in: .whitespaces).isEmpty { return "No ideas match “\(search)”." }
        if minConviction > 0 { return "No ideas at ≥ \(Int(minConviction * 100))% signal strength — lower the signal-strength filter." }
        if filter != .all { return "No \(filter.rawValue.lowercased()) ideas in this scan." }
        if !sourceIsEmpty { return "No ideas qualify for this view — try a different rules sort." }
        return "No ideas in this scan."
    }

    private func rewardRisk(_ idea: StockSageIdea) -> Double {
        StockSageIdeaProjection.rewardRisk(idea)
    }

    @ViewBuilder private var ideasHeaderBlurb: some View {
        Text("AI badges are unvalidated; failed checks stay drafts. Ranking, filters and money calculations use rules, not model-generated probabilities. Assessments use selected Massive news when external access is enabled.")
            .font(.caption).foregroundStyle(DS.Palette.warningSoft)
            .fixedSize(horizontal: false, vertical: true)
        if let cal = store.convictionCalibration {
            if cal.method == .identity {
                Label("EV win-rates are assumed; a validated fitted rate is not available.", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: fontCaveat, weight: .semibold)).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(cal.chipHelp)
            } else {
                Label("EV win-rates \(cal.method == .platt ? "fitted" : "measured") from \(cal.sampleSize) realized trades (your journal, else the backtest)", systemImage: "checkmark.seal.fill")
                    .font(.system(size: fontCaveat, weight: .semibold)).foregroundStyle(DS.Palette.successSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(cal.chipHelp)
            }
        } else {
            Label("EV win-rates are an assumed estimate — run the Strategy backtest to calibrate", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: fontCaveat, weight: .semibold)).foregroundStyle(DS.Palette.warningSoft)
                .fixedSize(horizontal: false, vertical: true)
                .help("Until a backtest runs, EV uses a cautious hand-set win-prob band (\(StockSageExpectedValue.assumedWinBandLabel)), not measured rates.")
        }
    }

    @ViewBuilder private func ideasSecondaryActions(_ shown: [StockSageIdea]) -> some View {
        // EXPORT-03: sample/QA-seeded prices are indistinguishable from live once pasted —
        // hide the export entirely rather than caveat it.
        if !shown.isEmpty && !store.isSampleData {   // matches what would actually be copied (post sort+filter)
            Button {
                // EXPORT-04: same batch-lookup helpers round F hoisted for the board's
                // per-card Held/Journal lines — populates the CSV's optional trailing
                // heldShares/closedTrades columns so the spreadsheet keeps the doubling flag.
                let heldShares = StockSagePortfolio.holdingBySymbol(in: portfolio.positions)
                    .mapValues(\.shares)
                let closedTrades = StockSageJournal.historyBySymbol(in: journal.trades)
                    .mapValues(\.count)
                                        PlatformClipboard.copy(StockSageIdeasCSV.csv(shown, heldShares: heldShares, closedTrades: closedTrades))
                ideasCopied = true
                Task { try? await Task.sleep(for: .seconds(2)); ideasCopied = false }
            } label: {
                Label(ideasCopied ? "Copied" : "Copy CSV", systemImage: ideasCopied ? "checkmark" : "doc.on.clipboard")
            }
            .buttonStyle(.bordered).controlSize(.large).tint(.secondary)
            .help("Copy rules-ranked ideas as CSV (rules action/conviction/levels/weight/rationale), not AI assessments")
            .accessibilityLabel("Copy ideas board as CSV")
        }
        if store.isLoadingIdeas {
            Button { store.cancelIdeasRefresh() } label: {
                Label("Cancel", systemImage: "xmark")
            }
            .buttonStyle(.bordered).controlSize(.large).tint(.secondary)
            .help("Stop the in-progress ideas scan")
            .accessibilityLabel("Cancel ideas analysis")
        }
    }

    private var ideasRefreshButton: some View {
        Button { Task { await store.refreshIdeas() } } label: {
            HStack(spacing: 6) {
                Group {
                    if store.isLoadingIdeas { ProgressView().controlSize(.small).tint(.white) }
                    else { Image(systemName: "wand.and.stars").font(.system(size: mvFont11, weight: .semibold)) }
                }
                Group {
                    if store.isLoadingIdeas, let p = store.ideasProgress, p.total > 0 {
                        Text("Loading \(p.current)/\(p.total)…")
                    } else {
                        Text(store.isLoadingIdeas ? "Analyzing…" : "Find ideas")
                    }
                }
                .font(.callout.weight(.medium))
                .contentTransition(.opacity)
            }
        }
        .buttonStyle(.borderedProminent).controlSize(.large)
        .disabled(store.isLoadingIdeas)
        .help("First scan of the day covers all \(StockSageUniverse.worldwide.count) names and takes several minutes — results stream in as they complete.")
        // POST2420-COPY item 7: this button is the ONLY progress indicator for the
        // minutes-long scan — give it an explicit label + a value that tracks "N of M"
        // as ideasProgress updates, so VoiceOver's value-change announcements carry the
        // live count instead of relying on the synthesized label alone.
        .accessibilityLabel(store.isLoadingIdeas ? "Scanning ideas" : "Find ideas")
        .accessibilityValue(store.isLoadingIdeas
                             ? (store.ideasProgress.map { "\($0.current) of \($0.total)" } ?? "")
                             : "")
    }

    private func ideasHeader(_ shown: [StockSageIdea]) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            #if os(macOS)
            HStack(spacing: DS.Space.sm) {
                Text("Research board").font(.title3.weight(.semibold))
                Spacer()
                ideasSecondaryActions(shown)
                ideasRefreshButton
            }
            #else
            Text("Research board").font(.title3.weight(.semibold))
            ideasRefreshButton
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DS.Space.sm) { ideasSecondaryActions(shown) }
                VStack(alignment: .leading, spacing: DS.Space.sm) { ideasSecondaryActions(shown) }
            }
            #endif
            ideasHeaderBlurb
            DisclosureGroup(isExpanded: $ideasNotesExpanded) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Rules-based what / when / how-much across the \(StockSageUniverse.worldwide.count)-name analyzed universe (\(Self.worldwideEquityCount) equities), on 1-year history.")
                    // POST2420-COPY item 4: interpolates the live universe count, never a
                    // literal, so it can't drift from StockSageUniverse.worldwide as the
                    // universe grows. Guarded to a FULL scan only (never a retry — a retry's
                    // `ideasProgress.total` is `ideasMissing.count`, always well under the full
                    // universe size).
                    if store.isLoadingIdeas, let p = store.ideasProgress, p.total >= StockSageUniverse.worldwide.count {
                        Text("Scanning the \(StockSageUniverse.worldwide.count)-name universe — first scan of the day takes several minutes; results stream in as they complete.")
                    }
                    if ideaSort == .ev && StockSageAdvisor.turnOfMonthEnabled && !store.seasonality.isEmpty {
                        Text("Ranking includes a small seasonal month tilt (each name’s calendar-month history, capped ±0.03 rank units) — a weak, backward-looking tendency, not a forecast.")
                    }
                    Text(StockSageAdvisor.caveat)
                }
                .font(.system(size: fontChipLabel)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            } label: {
                Text("How this board is built (\(Self.ideasTier2NoteCount(isLoadingIdeas: store.isLoadingIdeas, progress: store.ideasProgress, universeCount: StockSageUniverse.worldwide.count, isEVSort: ideaSort == .ev, turnOfMonthEnabled: StockSageAdvisor.turnOfMonthEnabled, hasSeasonality: !store.seasonality.isEmpty)) notes)")
                    .font(.system(size: fontChipLabel, weight: .semibold)).foregroundStyle(.secondary)
            }
            .tint(DS.Palette.textSecondary)
            // iPhone: calibration caveat at FULL card width, below the title/CTA row. Tier-1 —
            // stays outside the disclosure above (see ideasHeaderBlurb doc comment).
            if let when = store.ideasUpdated {
                // POST2420-COPY item 1(b): a re-scan already in progress must never instruct
                // the user to start one — `store.ideasIsStale` is keyed on `ideasUpdated`,
                // which only advances when the WHOLE scan commits, so mid-scan it can still
                // read stale from the PRIOR scan while a fresh one streams in. Factual
                // in-progress form instead of the "re-scan for current ideas" call-to-action.
                // UI#15: Tier-1 — freshness is fail-closed (honesty floor) and must never be
                // foldable, so this line is untouched by the Tier-2 regrouping above.
                Text(store.isLoadingIdeas
                     ? "Last full analysis \(when.formatted(.relative(presentation: .named))) — re-scan in progress, results streaming in · ranked by \(ideaSort.label.lowercased())"
                     : (store.ideasIsStale
                        ? "⚠︎ Analyzed \(when.formatted(.relative(presentation: .named))) — over 4h old; re-scan for current ideas · ranked by \(ideaSort.label.lowercased())"
                        : "Analyzed \(Self.timeFormatter.string(from: when)) · ranked by \(ideaSort.label.lowercased())"))
                    .font(.caption2).foregroundStyle(store.isLoadingIdeas ? .secondary : (store.ideasIsStale ? DS.Palette.warningSoft : .secondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if store.scanThrottled {
                Label("Scan stopped early — feed throttling; results for the names already scanned are shown. Use “Retry failed” below or re-run Find ideas.", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: fontCaveat)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Scan stopped early — feed throttling. Results for the names already scanned are shown. Use Retry failed below or re-run Find ideas.")
            }
            if !store.ideasMissing.isEmpty {
                let miss = store.ideasMissing
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: fontCaveat)).foregroundStyle(DS.Palette.warningSoft)
                        .accessibilityHidden(true)
                    // POST2420-COPY item 3: `missingAfterScan` (the source of `ideasMissing`) can't
                    // currently distinguish "fetched but failed" from "never attempted" — after a
                    // throttle trip most of the universe's misses are the latter (the scan
                    // stopped before reaching them), so "couldn't be fetched" overclaimed an attempt
                    // that didn't happen. "not analyzed this scan" is honest for both cases without
                    // adding attempted-set bookkeeping.
                    Text("⚠︎ \(store.ideas.count) priced · \(miss.count) not analyzed this scan (\(miss.prefix(3).joined(separator: ", "))\(miss.count > 3 ? "…" : "")) — ranking covers only what loaded.")
                        .font(.system(size: fontCaveat)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button { Task { await store.retryFailedIdeas() } } label: {
                        Text("Retry failed").font(.caption2.weight(.semibold)).foregroundStyle(DS.Palette.accentText)
                    }
                    .buttonStyle(.plain).touchHitArea().disabled(store.isLoadingIdeas)
                    .accessibilityLabel("Retry analyzing the \(miss.count) symbols not analyzed this scan")
                }
            }
            if let err = store.ideasError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: fontCaveat)).foregroundStyle(DS.Palette.warningSoft)
            }
        }
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Divider() }
        // POST2420-COPY item 6: VoiceOver never learned a throttle trip stopped the scan unless
        // already focused on the banner — post an announcement the instant scanThrottled flips
        // true (false→true only; a retry that resets it back to false says nothing here, the
        // banner disappearing is enough).
        .onChange(of: store.scanThrottled) { old, new in
            guard !old, new else { return }
            AccessibilityNotification.Announcement(
                "Scan stopped early due to feed throttling. Results for the names already scanned are shown."
            ).post()
        }
        // POST2420-COPY item 7: the only progress indicator for the minutes-long scan is the
        // disabled Find-Ideas button — post a completion announcement on isLoadingIdeas
        // true→false so a VoiceOver user who stepped away from the button still learns the
        // scan ended, mirroring the throttle announcement's true-edge-only gate above.
        .onChange(of: store.isLoadingIdeas) { old, new in
            guard old, !new else { return }
            AccessibilityNotification.Announcement("Ideas scan finished.").post()
        }
    }

    private func ideaCard(_ idea: StockSageIdea,
                           holdingsBySymbol: [String: AggregatedHolding],
                           historyBySymbol: [String: (count: Int, totalR: Double, rDefinedCount: Int)]) -> some View {
        let a = idea.advice
        let snapshot = decisionSnapshot(for: idea)
        let cardVM = snapshot.cardViewModel
        let quoteText = StockSageMassive.covers(idea.symbol)
            ? StockSageNBBO.compactText(StockSageLiveStream.displayQuote(for: idea.symbol, in: live.quotes), exchanges: live.exchanges) : nil
        let earningsBadge = cardVM.earningsWarningBadge
        let hasFloorWarning = cardVM.hasFloorWarning
        // Legible reason for the earnings-aware rank: a chip when earnings are imminent/approaching.
        let earnFlag = StockSageExpectedValue.earningsRankFlag(for: idea, earnings: store.earnings)
        let extreme = idea.recentExtreme ?? .neither
        let extremeSpan = idea.recentExtremeSpan ?? idea.spark.count
        let held = holdingsBySymbol[idea.symbol.uppercased()]
        let jh = historyBySymbol[idea.symbol.uppercased()]
        // PERF-5: hoisted once — the chips row and the accessibility label closure below both
        // used to recompute these independently (near-doubling the card's cost). Same guard
        // chains as the render sites they replace, so this is parity by construction.
        let ev = StockSageExpectedValue.ev(for: idea, calibration: store.convictionCalibration)
        let vel = ideaSort == .velocity
            ? StockSageExpectedValue.velocity(for: idea, holds: velocityHolds, calibration: store.convictionCalibration)
            : nil
        let atRisk: PositionSize? = {
            guard let stop = a.stopPrice, let acct = StockSageInput.positiveAmount(sizerAccount),
                  let rp = StockSageInput.percent(sizerRiskPct) else { return nil }
            return sizedPosition(account: acct, riskFraction: rp / 100, symbol: idea.symbol, entry: idea.price, stop: stop)
        }()
        let hovered = hoveredIdeaID == idea.id
        let boardIsStale = Self.cardIsStale(generatedAt: idea.generatedAt, now: displayDate, priceAsOf: idea.priceAsOf)
        let priceIsStale = Self.staleAsOfPrice(idea.priceAsOf, now: displayDate) != nil
        // QA-4+F1 (density rework): ONE seam for which conditional chips are
        // visible — see IdeaChipPlan's doc for the priority order + why the
        // action badge/EV chip stay uncounted. Computed once per card; both the
        // render site below and the a11y label builder consume this SAME list,
        // so they can never desync (the prior bug: two hand-copied `chipsSoFar`
        // computations, one of which didn't even see confluence/extreme as
        // droppable).
        let visibleChips = IdeaChipPlan.visibleChips(
            stale: boardIsStale, earnings: earningsBadge != nil, floor: hasFloorWarning,
            heldOrTraded: held != nil || jh != nil, delta: store.scanDeltas[idea.symbol] != nil,
            extreme: extreme != .neither, confluence: a.timeframeAligned)
        let identity = Group {
            VStack(alignment: .leading, spacing: 2) {
                Text(idea.symbol).font(.system(size: mvFont15, weight: .bold, design: .rounded)).foregroundStyle(.white)
                if let n = StockSageTadawulNames.displayLine(for: idea.symbol) {
                    Text(n).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(Self.phoneMarketLabel(idea.market)).font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                    // VoiceOver keeps the FULL group name including the cohort tag —
                    // the phone drops it visually for space, not from the data.
                    .accessibilityLabel(idea.market)
            }
        }
        let statusChips = Group {
            // Staleness badge — mirrors watchlist card pattern.
            if visibleChips.contains(.stale) {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.system(size: mvFont10)).foregroundStyle(DS.Palette.warningSoft)
                    .help(priceIsStale ? "This idea's price is not from today — tap Refresh for a current read" : "This idea's analysis is over 4h old — tap Refresh for a current read")
                    .accessibilityLabel(priceIsStale ? "This idea's price is stale — not from today" : "This idea's analysis is stale — over 4 hours old")
            }
            // Risk warnings first: earnings and floor before EV.
            if visibleChips.contains(.earnings) {
                Text(earningsBadge ?? earnFlag.badge)
                    .font(.system(size: fontChipLabel, weight: .semibold))
                    .foregroundStyle(earnFlag.isDemoted ? DS.Palette.warningSoft : .secondary)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                    .modifier(IdeaChipChrome(tint: earnFlag.isDemoted ? DS.Palette.warningSoft : DS.Palette.surfaceStroke))
                    .help(store.earnings[idea.symbol.uppercased()]?.note ?? "Upcoming earnings — binary event risk; a protective stop may gap through it.")
            }
            if visibleChips.contains(.floor) {
                Text("costs > edge")
                    .font(.system(size: fontChipLabel, weight: .semibold))
                    .foregroundStyle(DS.Palette.warningSoft)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                    .modifier(IdeaChipChrome(tint: DS.Palette.warningSoft))
                    .explain(String(format: "Net EV/day after est. costs is under %.3fR/day — de-ranked on the velocity board. See the detail sheet for the full net-cost breakdown.", StockSageExpectedValue.minNetEVPerDayFloor))
                    .accessibilityLabel("Below net-cost floor — costs exceed edge; de-ranked on velocity board")
            }
            // At-the-extreme chip: neutral descriptive fact, not a signal — deliberately
            // secondary/plain styling (no success/danger tint) so it never implies good/bad.
            // Lowest-priority-but-one in IdeaChipPlan — droppable under the cap.
            if visibleChips.contains(.extreme) {
                Text(extreme == .atHigh ? "At \(extremeSpan)-day high" : "At \(extremeSpan)-day low")
                    .font(.system(size: fontChipLabel, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                    .modifier(IdeaChipChrome(tint: DS.Palette.surfaceStroke))
                    .help("Latest close is the highest/lowest of the last \(extremeSpan) daily closes — context, not a buy/sell signal.")
                    .accessibilityLabel(extreme == .atHigh ? "At the high of the last \(extremeSpan) days" : "At the low of the last \(extremeSpan) days")
            }
            if visibleChips.contains(.heldOrTraded), let held, let jh {
                let rNote = jh.rDefinedCount != jh.count ? " (R defined on \(jh.rDefinedCount))" : ""
                Text("Held · \(numString(held.shares)) sh · \(jh.count)x")
                    .font(.system(size: fontChipLabel, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                    .modifier(IdeaChipChrome(tint: DS.Palette.surfaceStroke))
                    .help(String(format: "You hold %@ shares @ %@ (avg cost). Your journal: %d closed trades on %@, realized %+.1fR total%@. Context only — not part of ranking.", numString(held.shares), adaptivePrice(held.costBasis), jh.count, idea.symbol, jh.totalR, rNote))
                    .accessibilityLabel(String(format: "You hold %@ shares of %@ at an average cost of %@. Your journal: %d closed trades, realized %+.1fR total%@. Context only, not part of ranking.", numString(held.shares), idea.symbol, adaptivePrice(held.costBasis), jh.count, jh.totalR, rNote))
            } else if visibleChips.contains(.heldOrTraded), let held {
                Text("Held · \(numString(held.shares)) sh")
                    .font(.system(size: fontChipLabel, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                    .modifier(IdeaChipChrome(tint: DS.Palette.surfaceStroke))
                    .help("You hold \(numString(held.shares)) shares @ \(adaptivePrice(held.costBasis)) (avg cost). Context only — not part of ranking.")
                    .accessibilityLabel("You hold \(numString(held.shares)) shares of \(idea.symbol) at an average cost of \(adaptivePrice(held.costBasis)). Context only, not part of ranking.")
            } else if visibleChips.contains(.heldOrTraded), let jh {
                let rNote = jh.rDefinedCount != jh.count ? " (R defined on \(jh.rDefinedCount))" : ""
                Text("Traded \(jh.count)x")
                    .font(.system(size: fontChipLabel, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                    .modifier(IdeaChipChrome(tint: DS.Palette.surfaceStroke))
                    .help(String(format: "Your journal: %d closed trades on %@, realized %+.1fR total%@. Context only — not part of ranking.", jh.count, idea.symbol, jh.totalR, rNote))
                    .accessibilityLabel(String(format: "Your journal: %d closed trades on %@, realized %+.1fR total%@. Context only, not part of ranking.", jh.count, idea.symbol, jh.totalR, rNote))
            }
            if visibleChips.contains(.delta), let delta = store.scanDeltas[idea.symbol] {
                let label: String = {
                    switch delta {
                    case .new: return "New"
                    case .actionChanged(let previous): return "was \(previous)"
                    }
                }()
                Text(label)
                    .font(.system(size: fontChipLabel, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                    .modifier(IdeaChipChrome(tint: DS.Palette.surfaceStroke))
                    .help(delta == .new
                          ? "New on the board since the last full scan — wasn't in the ranked ideas before."
                          : "The action changed since the last full scan.")
                    .accessibilityLabel(delta == .new
                          ? "New on the board since the last full scan"
                          : label)
            }
            // Opportunity signals after warnings.
            // "(gross)" label — consistent with fast-lane row.
            // monospacedDigit + minWidth so EV aligns across cards.
            if let ev, let evText = cardVM.evText {
                Text(evText)
                    .font(.system(size: fontChipLabel, weight: .semibold).monospacedDigit())
                    .foregroundStyle(ev.isPositive ? DS.Palette.successSoft : DS.Palette.warningSoft)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                    .modifier(IdeaChipChrome(tint: ev.isPositive ? DS.Palette.successSoft : DS.Palette.warningSoft))
                    .frame(minWidth: 72, alignment: .trailing)
                    .explain("Gross EV — before est. round-trip costs. The detail sheet's Evidence section shows gross + net velocity, and the net-cost breakdown. Conviction→win-prob estimate × reward:risk. An estimate, not a forecast.")
            }
            if visibleChips.contains(.confluence) {
                let bearish = a.action == .sell || a.action == .reduce
                Text("3-TF confluence")
                    .font(.system(size: fontChipLabel, weight: .semibold))
                    .foregroundStyle(bearish ? DS.Palette.dangerSoft : DS.Palette.successSoft)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                    .modifier(IdeaChipChrome(tint: bearish ? DS.Palette.dangerSoft : DS.Palette.successSoft))
                    .help(a.confluenceNote ?? "1-month, daily, and 1-year trends all agree — a breadth read, not a probability of profit.")
                    .accessibilityLabel(a.confluenceNote ?? "Three-timeframe confluence")
            }
        }
        let quickActions = Group {
            if a.targetPrice != nil || a.stopPrice != nil {
            Menu {
                // Direction derives from where the level sits vs the CURRENT price — a
                // sell/reduce (short) idea's target is BELOW and stop ABOVE, so hardcoding
                // .above/.below would create alerts that are already met (fire a meaningless
                // notification immediately, disarm) while the REAL level-cross never notifies.
                if let t = a.targetPrice {
                    let dir: PriceAlert.Direction = t > idea.price ? .above : .below
                    Button { store.addPriceAlert(symbol: idea.symbol, target: t, direction: dir) } label: {
                        Label("Alert \(dir.symbol) \(adaptivePrice(t)) (target)", systemImage: "target")
                    }
                }
                if let s = a.stopPrice {
                    let dir: PriceAlert.Direction = s > idea.price ? .above : .below
                    Button { store.addPriceAlert(symbol: idea.symbol, target: s, direction: dir) } label: {
                        Label("Alert \(dir.symbol) \(adaptivePrice(s)) (stop)", systemImage: "shield.lefthalf.filled")
                    }
                }
                // (no "alert at current price" — it would be already-met and fire immediately)
            } label: {
                Image(systemName: "bell.badge")
                    .font(.system(size: mvFont12, weight: .semibold)).foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton).fixedSize().touchHitArea()
            .help("Set a price alert for \(idea.symbol)")
            .accessibilityLabel("Set a price alert for \(idea.symbol)")
            }
            Button { Task { await store.runBacktest(symbol: idea.symbol) } } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: mvFont12, weight: .semibold)).foregroundStyle(.secondary)
            }
            .buttonStyle(LuxPressStyle()).touchHitArea().disabled(store.isBacktesting)
            .help("Backtest \(idea.symbol) over 5 years")
            .accessibilityLabel("Backtest \(idea.symbol)")
        }
        return VStack(alignment: .leading, spacing: IdeaSpace.stack) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: IdeaSpace.chipGap) {
                    identity
                    Spacer(minLength: IdeaSpace.chipGap)
                    StockSageAIBadge(idea: idea, store: store)
                }
                VStack(alignment: .leading, spacing: IdeaSpace.stack) {
                    identity
                    StockSageAIBadge(idea: idea, store: store)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: IdeaSpace.chipGap) {
                    statusChips
                    Spacer(minLength: 0)
                    quickActions
                }
                VStack(alignment: .leading, spacing: IdeaSpace.chipGap) {
                    statusChips
                    HStack(spacing: IdeaSpace.chipGap) { quickActions }
                }
            }
            signalBlocks(a.conviction, color: a.action == .avoid ? DS.Palette.textSecondary : actionColor(a.action))
                .help(store.convictionCalibration.map { cal in
                    cal.method == .identity
                    ? "Signal strength — a rules-based score; win-rate currently ASSUMED — conviction, capped at the conservative ~\(StockSageExpectedValue.assumedWinBandLabel) prior when the sample is too thin to validate out-of-sample, is used as the win probability (identity floor), not measured from outcomes."
                    : "Signal strength — a rules-based score; win-rate \(cal.method == .platt ? "fitted" : "measured") from \(cal.sampleSize) realized trades."
                } ?? "Signal strength — a rules-based score, not a probability. Estimated win-rate range ~\(StockSageExpectedValue.assumedWinBandLabel), not a forecast.")
            if idea.spark.count >= 2 {
                Sparkline(values: idea.spark)
                    .stroke(Self.sparkColor(idea.spark),
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .frame(height: 22)
                    .opacity(0.9)
                    .accessibilityHidden(true)
            }
            if workspaceTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: IdeaSpace.stack) {
                    ideaMetricsRow(idea, atRisk: atRisk, vel: vel, netRR: snapshot.netRR)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: IdeaSpace.chipGap) { ideaMetricsRow(idea, atRisk: atRisk, vel: vel, netRR: snapshot.netRR) }
                        .fixedSize(horizontal: true, vertical: false)
                    // Each fallback group must wrap too: five or six plan values still
                    // truncate in one phone-width row even after separating the risk group.
                    VStack(alignment: .leading, spacing: IdeaSpace.stack) {
                        LazyVGrid(columns: financialMetricColumns, alignment: .leading, spacing: IdeaSpace.stack) {
                            ideaRiskMetrics(idea, atRisk: atRisk)
                        }
                        LazyVGrid(columns: financialMetricColumns, alignment: .leading, spacing: IdeaSpace.stack) {
                            ideaPlanMetrics(idea, vel: vel, netRR: snapshot.netRR)
                        }
                    }
                }
            }
            if let quoteText { StockSageNBBOCompactView(text: quoteText) }
            let rationaleLine = a.rationale.prefix(2).joined(separator: " · ") + " · " + a.regime.rawValue
            let rationaleHelp = a.rationale.joined(separator: "\n") + "\n\nRegime: " + a.regime.rawValue
            Text(rationaleLine)
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .help(rationaleHelp)
        }
        .padding(IdeaSpace.cardPad)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(boardIsStale ? 0.85 : 1.0)   // dim stale cards — 0.85 keeps .secondary text ≥4.5:1 AA (was 0.75 → 3.84:1); clock badge + a11y label + help still carry staleness
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .fill(hovered ? DS.Palette.surface : DS.Bezel.cardFill)
                .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(hovered ? DS.Palette.accent.opacity(0.35) : DS.Palette.surfaceStroke, lineWidth: 1))
        // Leading accent whose intensity scales with conviction — high-conviction ideas
        // stand out at a glance (EV is ~uniform because targets are pinned ~2:1).
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(actionColor(a.action).opacity(0.25 + 0.75 * a.conviction))
                .frame(width: 3).padding(.vertical, 8)
                .accessibilityHidden(true)
        }
        #if os(iOS)
        .scaleEffect(hovered ? 1.008 : 1.0)
        #endif
        .shadow(color: DS.Palette.accent.opacity(hovered ? 0.10 : 0), radius: 10, y: 3)
        .animation(DS.Motion.smooth, value: hovered)
        // One combined, activatable element (mirrors the watchlist card): the
        // custom label carries the conviction, the DEFAULT action opens the detail
        // sheet (VoiceOver double-tap), and Backtest is a named rotor action — so
        // both stay reachable WITHOUT losing the summary (the `.contain` attempt
        // dropped the label and left the tap non-activatable).
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel({ () -> String in
            var label = "\(idea.symbol), \(aiAssessments.accessibility(for: idea, store: store)), signal strength: \(Self.signalBlockCount(a.conviction)) of 5 signal blocks, rules-based, not a probability"
            switch earnFlag {
            case .demoted(let d):     label += ", earnings imminent in about \(d) days — demoted in the rank"
            case .approaching(let d): label += ", earnings approaching in about \(d) days"
            case .clear, .unknown:    break
            }
            // The explicit label on a .combine element REPLACES the synthesized child labels,
            // so the staleness clock badge's own accessibilityLabel is never spoken — convey
            // it here (the opacity dimming is invisible to VoiceOver too).
            if boardIsStale { label += priceIsStale ? ", this idea's price is not from today" : ", this idea's analysis is over 4 hours old" }
            if hasFloorWarning { label += ", below net-cost floor, de-ranked" }
            if visibleChips.contains(.extreme) {
                label += extreme == .atHigh ? ", at \(extremeSpan)-day high" : ", at \(extremeSpan)-day low"
            }
            if visibleChips.contains(.heldOrTraded), let held, let jh {
                let rNote = jh.rDefinedCount != jh.count ? " (R defined on \(jh.rDefinedCount))" : ""
                label += ", " + String(format: "you hold %@ shares of %@ at an average cost of %@. Your journal: %d closed trades, realized %+.1fR total%@. Context only, not part of ranking.", numString(held.shares), idea.symbol, adaptivePrice(held.costBasis), jh.count, jh.totalR, rNote)
            } else if visibleChips.contains(.heldOrTraded), let held {
                label += ", you hold \(numString(held.shares)) shares of \(idea.symbol) at an average cost of \(adaptivePrice(held.costBasis)). Context only, not part of ranking."
            } else if visibleChips.contains(.heldOrTraded), let jh {
                let rNote = jh.rDefinedCount != jh.count ? " (R defined on \(jh.rDefinedCount))" : ""
                label += ", " + String(format: "your journal: %d closed trades on %@, realized %+.1fR total%@. Context only, not part of ranking.", jh.count, idea.symbol, jh.totalR, rNote)
            }
            if visibleChips.contains(.delta), let delta = store.scanDeltas[idea.symbol] {
                switch delta {
                case .new: label += ", new this scan"
                case .actionChanged(let previous): label += ", was \(previous)"
                }
            }
            if let evText = cardVM.evText, ev != nil {
                label += ", " + evText.replacingOccurrences(of: " (gross)", with: " gross")
            }
            if visibleChips.contains(.confluence) {
                label += ", " + (a.confluenceNote ?? "three-timeframe confluence")
            }
            if ideaSort == .velocity, let vel {
                label += String(format: ", velocity %+.3fR per day", vel)
            }
            label += ", price \(adaptivePrice(idea.price))"
            if let quoteText { label += ", " + quoteText }
            if let src = Self.sourceTagLabel(isSampleData: store.isSampleData, loadedFromCache: store.loadedFromCache, priceAsOf: idea.priceAsOf, now: displayDate, priceSource: idea.priceSource, symbol: idea.symbol) {
                label += " (\(src))"
            }
            if let stop = a.stopPrice, idea.price > 0 {
                let stopPct = abs(idea.price - stop) / idea.price * 100
                label += ", stop \(adaptivePrice(stop)) (\(String(format: "%.1f%%", stopPct)))"
            } else if let stop = a.stopPrice {
                label += ", stop \(adaptivePrice(stop))"
            }
            if let ps = atRisk {
                label += ", at risk \(approxAmount(ps.dollarsAtRisk, symbol: idea.symbol)), \(ps.shares) shares"
            }
            if let target = a.targetPrice {
                label += ", target \(adaptivePrice(target))"
            }
            if a.suggestedWeight > 0 {
                label += String(format: ", base size %.1f%%", a.suggestedWeight * 100)
                if let vr = idea.volRegime, vr.sizingMultiplier < 0.85 {
                    label += String(format: ", vol-adjusted size %.1f%%", a.suggestedWeight * vr.sizingMultiplier * 100)
                }
            }
            let rr = rewardRisk(idea)
            if rr > 0 { label += String(format: ", reward to risk %.1f", rr) }
            if let mq = idea.momentumQuality {
                let mqLabel = mq >= 2.0 / 3.0 ? "hot" : mq >= 1.0 / 3.0 ? "mixed" : "cold"
                label += ", momentum \(mqLabel)"
            }
            // C1 wave: the explicit label silences all child text, which had dropped the
            // rationale entirely — including engine-appended ⚠ honesty notes (left-tail,
            // erratic vol, vol-regime brake) that live ONLY in rationale. Speak the first
            // bullet plus every ⚠ bullet (deduped), mirroring the sheet's "Why:".
            if let first = a.rationale.first { label += ". Why: \(first)" }
            for warn in a.rationale.dropFirst() where warn.hasPrefix("⚠") { label += ". \(warn)" }
            return label
        }())
        .accessibilityHint("Opens full advice and backtest")
        .accessibilityIdentifier("ideas.result.\(idea.symbol)")
        .accessibilityAction { selectedIdea = idea }
        .accessibilityAction(named: "Backtest") { Task { await store.runBacktest(symbol: idea.symbol) } }
        .accessibilityAction(named: "Set price alert") {
            // Same level-vs-price direction rule as the alert Menu — hardcoded .above/.below
            // creates already-met (instantly dead) alerts on sell/reduce (short) ideas.
            if let t = a.targetPrice { store.addPriceAlert(symbol: idea.symbol, target: t, direction: t > idea.price ? .above : .below) }
            else if let s = a.stopPrice { store.addPriceAlert(symbol: idea.symbol, target: s, direction: s > idea.price ? .above : .below) }
        }
        .contentShape(Rectangle())
        .onTapGesture { selectedIdea = idea }
        .onHover { over in
            withAnimation(DS.Motion.smooth) {
                if over { hoveredIdeaID = idea.id }
                else if hoveredIdeaID == idea.id { hoveredIdeaID = nil }
            }
        }
        .contextMenu {
            Button { copyIdeaPlan(idea) } label: { Label("Copy trade plan", systemImage: "doc.on.clipboard") }
            Button { selectedIdea = idea } label: { Label("Open details", systemImage: "info.circle") }
            if a.targetPrice != nil || a.stopPrice != nil { Divider() }
            // Same level-vs-price direction rule as the alert Menu (see comment there).
            if let t = a.targetPrice {
                let dir: PriceAlert.Direction = t > idea.price ? .above : .below
                Button { store.addPriceAlert(symbol: idea.symbol, target: t, direction: dir) } label: {
                    Label("Alert \(dir.symbol) target", systemImage: "target")
                }
            }
            if let s = a.stopPrice {
                let dir: PriceAlert.Direction = s > idea.price ? .above : .below
                Button { store.addPriceAlert(symbol: idea.symbol, target: s, direction: dir) } label: {
                    Label("Alert \(dir.symbol) stop", systemImage: "shield.lefthalf.filled")
                }
            }
        }
        .help("Tap for full advice + backtest · right-click to copy the plan or set an alert")
    }

    private func publishDetailQuote(_ quote: StockSageQuoteService.LiveQuote) -> StockSageIdea? {
        store.mergeLiveQuotes([quote.symbol.uppercased(): quote])
        return store.ideas.first(where: { $0.symbol.uppercased() == quote.symbol.uppercased() })
    }

    private func loadDetailEvidence(_ idea: StockSageIdea) async {
        guard !StockSageStore.isRunningTests, !ProcessInfo.processInfo.arguments.contains("--qa") else { return }
        await detailEvidence.load(for: idea, using: publishDetailQuote)
    }

    private func ideaPrice(_ idea: StockSageIdea) -> some View {
        IdeaPriceContent(source: Self.sourceTagLabel(isSampleData: store.isSampleData,
                loadedFromCache: store.loadedFromCache, priceAsOf: idea.priceAsOf,
                now: displayDate, priceSource: idea.priceSource, symbol: idea.symbol)) { source in
            if let source {
                ideaMetric("Price", adaptivePrice(idea.price), sub: source, subColor: .secondary, flash: idea.price)
            } else {
                ideaMetric("Price", adaptivePrice(idea.price), flash: idea.price)
            }
        }
    }

    /// Idea card metric row — macOS single-row form and the wide iOS ViewThatFits fallback.
    @ViewBuilder
    private func ideaMetricsRow(_ idea: StockSageIdea, atRisk: PositionSize?, vel: Double?, netRR: Double?) -> some View {
        let a = idea.advice
                // When sorted by velocity, show the sort key first so the
                // user can compare #3 vs #5 without opening the detail sheet.
                if ideaSort == .velocity, let vel {
                    ideaMetric("Vel.", String(format: "%+.3fR/d", vel), color: DS.Palette.successSoft)
                        // T14 (rotation-3 triage): "net-adjusted growth rate (costs + variance
                        // haircuts)" named the same ordering key the fastLane hover
                        // (StockSageGlossary.explain(.fastLane)) already names precisely —
                        // align on that naming instead of a second, divergent description.
                        .explain("Gross EV/day. The board ORDERS by per-day log-growth at ½-Kelly, cost-haircut, which can differ — two cards with similar gross Vel. may rank apart.")
                }
                ideaPrice(idea)
                if let stop = a.stopPrice, idea.price > 0 {
                    ideaMetric("Stop", adaptivePrice(stop), color: DS.Palette.dangerSoft,
                               sub: String(format: "%+.1f%% away", (stop - idea.price) / idea.price * 100), subColor: DS.Palette.dangerSoft)
                } else if let stop = a.stopPrice {
                    ideaMetric("Stop", adaptivePrice(stop), color: DS.Palette.dangerSoft)
                }
                if let stop = a.stopPrice, let ps = atRisk, let acct = StockSageInput.positiveAmount(sizerAccount) {
                    // Hoisted (iOS port): the nested-interpolation literal blew the type-checker
                    // budget under the iOS overload set — same class as the calc-wave timeout.
                    let riskAmt = approxAmount(ps.dollarsAtRisk, symbol: idea.symbol)
                    let riskPct = String(format: "%.2f", (usdAmount(ps.dollarsAtRisk, symbol: idea.symbol) ?? ps.dollarsAtRisk) / acct * 100)
                    let atRiskHelp = "Sizes the LOSS: a stop-out at \(adaptivePrice(stop)) costs ~\(riskAmt.dropFirst()) (\(riskPct)% of the account). Not a profit promise."
                    ideaMetric("At risk", "\(riskAmt) · \(ps.shares) sh", color: DS.Palette.warningSoft)
                        .help(atRiskHelp)
                }
                if let target = a.targetPrice {
                    ideaMetric("Target", adaptivePrice(target), color: DS.Palette.successSoft)
                }
                if a.suggestedWeight > 0 {
                    // "Base size" — the raw half-Kelly before regime/vol adjustments.
                    ideaMetric("Base size", String(format: "%.1f%%", a.suggestedWeight * 100), color: .primary)
                        .explain(Self.sizeMetricHelp)
                    // Vol-adj size when the brake materially cuts size (>15% cut).
                    // Label is "Vol-adj" — NOT "Effective" or "Final"; the Deploy plan still layers
                    // regime bias and correlation cuts on top, so this remains an intermediate step.
                    // nil volRegime → show nothing (honesty floor: no fabricated multiplier).
                    if let vr = idea.volRegime, vr.sizingMultiplier < 0.85 {
                        ideaMetric("Vol-adj", String(format: "%.1f%%", a.suggestedWeight * vr.sizingMultiplier * 100), color: DS.Palette.warningSoft)
                    }
                }
                let rr = rewardRisk(idea)
                if rr > 0 {
                    if let net = netRR,
                       net < rr {
                        #if os(iOS)
                        ideaMetric("R:R net", String(format: "%.1f→%.1f", rr, net))
                        #else
                        ideaMetric("R:R", String(format: "%.1f→%.1f net", rr, net))
                        #endif
                    } else {
                        ideaMetric("R:R", String(format: "%.1f", rr))
                    }
                }
                // Momentum dot on the main card, same logic as fastLaneRow.
                // nil momentumQuality → show nothing (honesty floor preserved).
                if let mq = idea.momentumQuality {
                    let mqHot   = mq >= 2.0 / 3.0
                    let mqMixed = mq >= 1.0 / 3.0
                    let mqColor = mqHot ? DS.Palette.successSoft : mqMixed ? DS.Palette.warningSoft : DS.Palette.dangerSoft
                    let mqLabel = mqHot ? "hot" : mqMixed ? "mixed" : "cold"
                    HStack(spacing: 3) {
                        Circle().fill(mqColor).frame(width: 5, height: 5)
                        Text(mqLabel).font(.system(size: mvFont8)).foregroundStyle(mqColor)
                    }
                    .help("Momentum read: ER trend + MACD histogram + 21-day return — short histories may use fewer than 3 signals. A 1-day blip is not a 3-12d win. Descriptive, not predictive.")
                }
                Spacer(minLength: 0)
    }

    /// UI#3 phone-split: risk-first row — Stop, At risk, momentum dot. Verbatim subset
    /// of `ideaMetricsRow` above, same conditionals, same relative order.
    @ViewBuilder
    private func ideaRiskMetrics(_ idea: StockSageIdea, atRisk: PositionSize?) -> some View {
        let a = idea.advice
                if let stop = a.stopPrice, idea.price > 0 {
                    ideaMetric("Stop", adaptivePrice(stop), color: DS.Palette.dangerSoft,
                               sub: String(format: "%+.1f%% away", (stop - idea.price) / idea.price * 100), subColor: DS.Palette.dangerSoft)
                } else if let stop = a.stopPrice {
                    ideaMetric("Stop", adaptivePrice(stop), color: DS.Palette.dangerSoft)
                }
                if let stop = a.stopPrice, let ps = atRisk, let acct = StockSageInput.positiveAmount(sizerAccount) {
                    // Hoisted (iOS port): the nested-interpolation literal blew the type-checker
                    // budget under the iOS overload set — same class as the calc-wave timeout.
                    let riskAmt = approxAmount(ps.dollarsAtRisk, symbol: idea.symbol)
                    let riskPct = String(format: "%.2f", (usdAmount(ps.dollarsAtRisk, symbol: idea.symbol) ?? ps.dollarsAtRisk) / acct * 100)
                    let atRiskHelp = "Sizes the LOSS: a stop-out at \(adaptivePrice(stop)) costs ~\(riskAmt.dropFirst()) (\(riskPct)% of the account). Not a profit promise."
                    ideaMetric("At risk", "\(riskAmt) · \(ps.shares) sh", color: DS.Palette.warningSoft)
                        .help(atRiskHelp)
                }
                // Momentum dot on the main card, same logic as fastLaneRow.
                // nil momentumQuality → show nothing (honesty floor preserved).
                if let mq = idea.momentumQuality {
                    let mqHot   = mq >= 2.0 / 3.0
                    let mqMixed = mq >= 1.0 / 3.0
                    let mqColor = mqHot ? DS.Palette.successSoft : mqMixed ? DS.Palette.warningSoft : DS.Palette.dangerSoft
                    let mqLabel = mqHot ? "hot" : mqMixed ? "mixed" : "cold"
                    HStack(spacing: 3) {
                        Circle().fill(mqColor).frame(width: 5, height: 5)
                        Text(mqLabel).font(.system(size: mvFont8)).foregroundStyle(mqColor)
                    }
                    .help("Momentum read: ER trend + MACD histogram + 21-day return — short histories may use fewer than 3 signals. A 1-day blip is not a 3-12d win. Descriptive, not predictive.")
                }
    }

    /// UI#3 phone-split: plan row — Vel. (kept first, per the "show the sort key
    /// first" comment on the metric itself), Price, Target, Base size, Vol-adj, R:R.
    /// Verbatim subset of `ideaMetricsRow` above, same conditionals, same relative order.
    @ViewBuilder
    private func ideaPlanMetrics(_ idea: StockSageIdea, vel: Double?, netRR: Double?) -> some View {
        let a = idea.advice
                // When sorted by velocity, show the sort key first so the
                // user can compare #3 vs #5 without opening the detail sheet.
                if ideaSort == .velocity, let vel {
                    ideaMetric("Vel.", String(format: "%+.3fR/d", vel), color: DS.Palette.successSoft)
                        // T14 (rotation-3 triage): "net-adjusted growth rate (costs + variance
                        // haircuts)" named the same ordering key the fastLane hover
                        // (StockSageGlossary.explain(.fastLane)) already names precisely —
                        // align on that naming instead of a second, divergent description.
                        .explain("Gross EV/day. The board ORDERS by per-day log-growth at ½-Kelly, cost-haircut, which can differ — two cards with similar gross Vel. may rank apart.")
                }
                ideaPrice(idea)
                if let target = a.targetPrice {
                    ideaMetric("Target", adaptivePrice(target), color: DS.Palette.successSoft)
                }
                if a.suggestedWeight > 0 {
                    // "Base size" — the raw half-Kelly before regime/vol adjustments.
                    ideaMetric("Base size", String(format: "%.1f%%", a.suggestedWeight * 100), color: .primary)
                        .explain(Self.sizeMetricHelp)
                    // Vol-adj size when the brake materially cuts size (>15% cut).
                    // Label is "Vol-adj" — NOT "Effective" or "Final"; the Deploy plan still layers
                    // regime bias and correlation cuts on top, so this remains an intermediate step.
                    // nil volRegime → show nothing (honesty floor: no fabricated multiplier).
                    if let vr = idea.volRegime, vr.sizingMultiplier < 0.85 {
                        ideaMetric("Vol-adj", String(format: "%.1f%%", a.suggestedWeight * vr.sizingMultiplier * 100), color: DS.Palette.warningSoft)
                    }
                }
                let rr = rewardRisk(idea)
                if rr > 0 {
                    if let net = netRR,
                       net < rr {
                        #if os(iOS)
                        ideaMetric("R:R net", String(format: "%.1f→%.1f", rr, net))
                        #else
                        ideaMetric("R:R", String(format: "%.1f→%.1f net", rr, net))
                        #endif
                    } else {
                        ideaMetric("R:R", String(format: "%.1f", rr))
                    }
                }
    }

    /// Copy the full honest trade plan for an idea to the clipboard.
    /// Honesty-floor fix: replaces the former hand-rolled one-liner that omitted
    /// the caveat, the net R:R, the pre-trade gate verdict, risk flags, and the "not a
    /// win probability" disclaimer. Now routes through the same fullPlanText(for:) helper
    /// the sheet's Copy-plan button uses — the card export can never disagree with the sheet.
    private func copyIdeaPlan(_ idea: StockSageIdea) {
                PlatformClipboard.copy(fullPlanText(for: idea))
    }

    /// Dates the paper scoreboard's full-book bound. nil when there is nothing marked to date.
    ///
    /// The marks are DAILY CLOSES, not live prices: on a weekend, a holiday, or a cache-served
    /// symbol (`isCacheFreshForToday` accepts a bar up to the 7-day staleness limit) the newest
    /// close can be days old. An unknown as-of fails CLOSED — it says the age is unverified rather
    /// than letting silence imply "today".
    nonisolated static func markAsOfLine(oldest: Date?, unknownCount: Int, marked: Int,
                                         now: Date) -> String? {
        guard marked > 0 else { return nil }
        if unknownCount >= marked {
            return "Marked at each position's latest daily close — bar dates unavailable, so the age of this bound is unverified."
        }
        guard let oldest else { return nil }
        let days = Int(now.timeIntervalSince(oldest) / 86_400)
        let age: String
        if days <= 0 { age = "today's close" }
        else if days == 1 { age = "a close 1 day old" }
        else { age = "a close \(days) days old" }
        let unknownClause = unknownCount > 0
            ? " \(unknownCount) of \(marked) mark(s) carried no bar date, so the book may be older still."
            : ""
        return "Oldest mark is \(age)." + unknownClause
    }

    /// The Signal-alerts panel's "held back" sentence, or nil when nothing was withheld.
    /// Pure + `nonisolated` so the copy is pinned by test without a live monitor or a view.
    /// Names ALL THREE brakes and interpolates their constants: the count also covers per-symbol
    /// cooldown and hysteresis refusals, so blaming the hourly cap alone would be a false
    /// statement, and hardcoding "8/hour" would silently rot if the constant moves.
    nonisolated static func suppressedPushSentence(held: Int) -> String? {
        guard held > 0 else { return nil }
        let noun = held == 1 ? "push alert was" : "push alerts were"
        let cooldownMinutes = Int((StockSageNotificationBudget.symbolCooldown / 60).rounded())
        let movePercent = String(format: "%.1f", StockSageNotificationBudget.hysteresisFraction * 100)
        return "\(held) \(noun) held back since the last one delivered — the hourly cap "
            + "(\(StockSageNotificationBudget.hourlyCap)/hour), the \(cooldownMinutes)-minute "
            + "per-symbol cooldown, or a move smaller than \(movePercent)%."
    }

    // Signal alerts — opt-in event log of flips / stop / target crossings.
    private var alertsPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "bell.badge.fill").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Signal alerts").font(.system(size: fontCardTitle, weight: .semibold)).foregroundStyle(.white)
                    // iPhone renders the description below the row at full width.
                    #if !os(iOS)
                    Text("Flags when an idea turns bullish/bearish or its price crosses the advised stop or target — between refreshes.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    #endif
                }
                Spacer()
                Toggle("", isOn: $store.alertsEnabled).labelsHidden().toggleStyle(.switch).tint(DS.Palette.accent)
            }
            // iPhone: description at FULL card width — beside the switch it wrapped to three
            // lines and collided with the toggle's touch target.
            #if os(iOS)
            explainer("Flags when an idea turns bullish/bearish or its price crosses the advised stop or target — between refreshes.")
            #endif
            if !store.alertsEnabled {
                Text("Off — turn on, then refresh ideas to start detecting events. Events fire on a crossing, so they don't repeat every refresh.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if store.alerts.isEmpty {
                // "no events yet" must not stand unqualified beside a non-zero held-back count.
                Text(monitor.suppressedAlertCount > 0
                     ? "On — no events in this log yet. They'll appear here when an idea flips or a stop/target is crossed on a future refresh."
                     : "On — no events yet. They'll appear here when an idea flips or a stop/target is crossed on a future refresh.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(Array(store.alerts.prefix(12).enumerated()), id: \.offset) { _, alert in
                    HStack(spacing: DS.Space.sm) {
                        Image(systemName: alertIcon(alert.kind))
                            .font(.system(size: mvFont11)).foregroundStyle(alert.isWarning ? DS.Palette.dangerSoft : DS.Palette.successSoft)
                            .frame(width: 14)
                        Text(alert.symbol).font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 64, alignment: .leading).lineLimit(1)
                        Text(alert.kind.rawValue).font(.caption2)
                            .foregroundStyle(alert.isWarning ? DS.Palette.dangerSoft : DS.Palette.successSoft)
                            .frame(width: 86, alignment: .leading)
                        Text(alert.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                }
                Button { store.clearAlerts() } label: {
                    Text("Clear").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.secondary)
                }.buttonStyle(.plain).touchHitArea()
            }
            // Honesty floor: the notification budget silently dropped these. Deliberately NOT
            // gated on `store.alertsEnabled` — that toggle controls this in-app event log
            // (StockSageAlerts.detect), not the monitor's pushes, so hiding withheld pushes
            // behind it would be the same silent drop in a new place.
            if let heldBack = MarketsView.suppressedPushSentence(held: monitor.suppressedAlertCount) {
                Text(heldBack)
                    .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .fill(DS.Bezel.cardFill)
                .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    private func alertIcon(_ kind: IdeaAlert.Kind) -> String {
        switch kind {
        case .flipBullish: return "arrow.up.right.circle.fill"
        case .flipBearish: return "arrow.down.right.circle.fill"
        case .stopBreach:  return "exclamationmark.triangle.fill"
        case .targetHit:   return "target"
        }
    }

    // Best opportunity now — the single highest positive-EV buy idea (money velocity).
    @ViewBuilder private var bestOpportunityCard: some View {
        if let best = StockSageExpectedValue.bestOpportunity(store.ideas, regime: store.regime, earnings: store.earnings, liquidity: store.liquidity, seasonality: store.seasonality, calibration: store.convictionCalibration) {
            let idea = best.idea, ev = best.ev
            let todayFirstSymbol = StockSageTodayPlan.rankedActions(
                store.ideas, account: StockSageInput.positiveAmount(sizerAccount),
                riskFraction: StockSageInput.percent(sizerRiskPct).map { $0 / 100 },
                holds: velocityHolds, calibration: store.convictionCalibration, marketRegime: store.regime,
                earnings: store.earnings, liquidity: store.liquidity,
                positions: portfolio.positions, journalTrades: journal.trades,
                mode: .equityExecutableFirst, max: 1,
                fxRatesToUSD: sizingFXRates(for: store.ideas.map(\.symbol))).first?.symbol
            let crownDivergenceSuffix = (todayFirstSymbol != nil && todayFirstSymbol != idea.symbol)
                ? " Today's plan leads with \(todayFirstSymbol!) — different lens." : ""
            // Round-H: this card presents a sized, placeable order (Entry/Stop/Target + "Size it
            // now") off `idea.price`, which can be a cache-served prior-UTC-day close even when
            // the scan itself just ran — same gap the board card (`Self.cardIsStale`) and detail
            // sheet (`Self.staleAsOfPrice`) already close. Computed once, reused by the visible
            // line below and folded into orderLabel for VoiceOver.
            let staleAsOf = Self.staleAsOfPrice(idea.priceAsOf, now: displayDate)
            let cardIsStaleOverall = Self.cardIsStale(generatedAt: idea.generatedAt, now: displayDate, priceAsOf: idea.priceAsOf)
            let analysisStaleOnly = cardIsStaleOverall && staleAsOf == nil
            let firstScanCaption = Self.firstScanProgressCaption(isLoadingIdeas: store.isLoadingIdeas, ideasUpdated: store.ideasUpdated, progress: store.ideasProgress)
            let snapshot = decisionSnapshot(for: idea)
            let cardGate = snapshot.gate
            // PERF: netEVR feeds both the visible sub metric and the spoken label — once.
            let cardNetEV = snapshot.netEVR
            // Spoken full order (precomputed OUTSIDE the ViewBuilder so the multi-clause concat does
            // not tip the card body over the type-checker budget). Earnings warning and over-size
            // caveat are folded in here so VoiceOver hears them (the .accessibilityLabel below
            // collapses the Button to one leaf, silencing the inner per-Text labels).
            let orderLabel: String = {
                var s = "Best rules-ranked opportunity: \(idea.symbol), \(aiAssessments.accessibility(for: idea, store: store)), rules-estimated EV \(String(format: "%.2f", ev.evR)) R gross, entry \(adaptivePrice(idea.price))"
                if let stop = idea.advice.stopPrice { s += ", stop \(adaptivePrice(stop))" }
                if let target = idea.advice.targetPrice { s += ", target \(adaptivePrice(target))" }
                if let staleAsOf {
                    s += ". Price as of \(staleAsOf.formatted(.relative(presentation: .named))) — not live; re-price before ordering"
                } else if analysisStaleOnly {
                    s += ". Analysis over 4h old — re-scan for a current read"
                }
                if let firstScanCaption { s += ". \(firstScanCaption)" }
                if let ep = store.earnings[idea.symbol.uppercased()], ep.isWarning {
                    s += ". Earnings risk: \(ep.note)"
                }
                if let stop = idea.advice.stopPrice, let acct = StockSageInput.positiveAmount(sizerAccount),
                   let rp = StockSageInput.percent(sizerRiskPct),
                   let ps = sizedPosition(account: acct, riskFraction: rp / 100, symbol: idea.symbol, entry: idea.price, stop: stop),
                   pctOfAccountUSD(ps, symbol: idea.symbol, account: acct) > 100 {    
                    s += ". Size warning: position exceeds account balance."
                }
                if let g = cardGate {
                    s += ". Pre-trade gate: \(g.decision == .blocked ? "do not trade" : g.decision.rawValue)."
                }
                if let net = cardNetEV {
                    s += String(format: ", about %+.2f R net estimated", net)
                }
                if let stop = idea.advice.stopPrice, let acct = StockSageInput.positiveAmount(sizerAccount),
                   let rp = StockSageInput.percent(sizerRiskPct),
                   let ps = sizedPosition(account: acct, riskFraction: rp / 100, symbol: idea.symbol, entry: idea.price, stop: stop) {
                    s += ". Size it now: \(StockSagePositionSizer.summaryLine(ps, riskPct: rp, symbol: idea.symbol, pctOverride: pctOfAccountUSD(ps, symbol: idea.symbol, account: acct)))"
                }
                if !tomTiltDisclosureSuffix.isEmpty {
                    s += ". Ranking includes a small seasonal month tilt."
                }
                // D1: same crown-divergence disclosure the CTA speaks — suffix carries its own
                // leading space + trailing period; add one separator only if `s` lacks it.
                if !crownDivergenceSuffix.isEmpty {
                    if !s.hasSuffix(".") { s += "." }
                    s += crownDivergenceSuffix
                }
                return s
            }()
            VStack(alignment: .leading, spacing: 6) {
            Button { selectedIdea = idea } label: {
                VStack(alignment: .leading, spacing: 6) {
                    let headingLayout = workspaceTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 8))
                    headingLayout {
                        Image(systemName: "bolt.fill").font(.system(size: mvFont13)).foregroundStyle(DS.Palette.accentText)
                        Text("Rules candidate").font(.headline).foregroundStyle(.white)
                        if let g = cardGate {
                            Text(g.decision == .blocked ? "DO NOT TRADE" : g.decision.rawValue.uppercased())
                                .font(.system(size: fontCaveat, weight: .bold))
                                .foregroundStyle(Self.badgeInk)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Self.gateChipColor(g.decision),
                                            in: Capsule())
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            Text(idea.symbol).font(.title2.weight(.semibold)).foregroundStyle(.white)
                            Spacer(minLength: 8)
                            calibrationChip
                            StockSageAIBadge(idea: idea, store: store)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text(idea.symbol).font(.title2.weight(.semibold)).foregroundStyle(.white)
                            calibrationChip
                            StockSageAIBadge(idea: idea, store: store)
                        }
                    }
                    if let name = StockSageTadawulNames.displayLine(for: idea.symbol) {
                        Text(name).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let firstScanCaption {
                        Text(firstScanCaption)
                            .font(.system(size: fontCaveat)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            .accessibilityHidden(true)
                    }
                    LazyVGrid(columns: workspaceTypeSize.isAccessibilitySize
                        ? [GridItem(.flexible(), alignment: .leading)]
                        : [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 14) {
                        ideaMetric("Est. EV", String(format: "%+.2fR (gross)", ev.evR),
                                   color: DS.Palette.successSoft,
                                   sub: cardNetEV.map { String(format: "≈%+.2fR net est.", $0) },
                                   subColor: .secondary)
                            .help(StockSageGlossary.explain(.ev))
                        ideaMetric("R:R (gross)", String(format: "%.1f:1", ev.rewardR))
                            .help("Gross reward:risk from entry/stop/target, before est. costs — the pre-trade gate evaluates the NET ratio; the ranked rows below flag when net R:R falls under 2:1.")
                        ideaMetric("Win est.", String(format: "~%.0f%%", ev.winProbEstimate * 100))
                        if idea.advice.suggestedWeight > 0 {
                            // "Base size" — raw half-Kelly before regime/vol adjustments.
                            ideaMetric("Base size", String(format: "%.1f%%", idea.advice.suggestedWeight * 100))
                                .explain(Self.sizeMetricHelp)
                        }
                    }
                    // Imminent-earnings warning (now that earnings are fed to the boards): a #1 pick
                    // reporting in days can gap through a protective stop — say so on the headline card.
                    if let ep = store.earnings[idea.symbol.uppercased()], ep.isWarning {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "calendar.badge.exclamationmark").font(.system(size: mvFont11))
                                .foregroundStyle(ep.severity == .imminent ? DS.Palette.dangerSoft : DS.Palette.warningSoft)
                            Text(ep.note).font(.caption2)
                                .foregroundStyle(ep.severity == .imminent ? DS.Palette.dangerSoft : DS.Palette.warningSoft)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityHidden(true)  // folded into orderLabel above so VoiceOver reads it once
                    }
                    // Reference levels stay readable at narrow widths and larger text sizes.
                    LazyVGrid(columns: workspaceTypeSize.isAccessibilitySize
                        ? [GridItem(.flexible(), alignment: .leading)]
                        : [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 14) {
                        ideaMetric("Entry", adaptivePrice(idea.price))
                        if let stop = idea.advice.stopPrice {
                            if idea.price > 0 {
                                // Signed distance-to-invalidation: raw (stop/price − 1)×100 — negative
                                // for longs (stop below price), positive for shorts (stop above). No abs().
                                let stopDistPct = (stop / idea.price - 1) * 100
                                ideaMetric("Stop", adaptivePrice(stop), color: DS.Palette.dangerSoft,
                                    sub: String(format: "%+.1f%% to stop", stopDistPct), subColor: DS.Palette.dangerSoft)
                            } else {
                                ideaMetric("Stop", adaptivePrice(stop), color: DS.Palette.dangerSoft)
                            }
                        }
                        if let target = idea.advice.targetPrice {
                            ideaMetric("Target", adaptivePrice(target), color: DS.Palette.successSoft)
                        }
                    }
                    // Round-H: the Entry/Stop/Target above and "Size it now" below are a
                    // placeable order — flag it when idea.price is off a stale (prior-UTC-day)
                    // cache price, same wording as the detail sheet's DEG-03 cue.
                    if let staleAsOf {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "clock.badge.exclamationmark").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                            Text("⚠︎ Price as of \(staleAsOf.formatted(.relative(presentation: .named))) — not live; re-price before ordering.")
                                .font(.system(size: fontCaveat)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityHidden(true)  // folded into orderLabel above so VoiceOver reads it once
                    } else if analysisStaleOnly {
                        // D3: the price bar itself is current but the advice/EV numbers behind
                        // this card were computed >4h ago — a different honesty gap than a stale
                        // price, so it gets its own wording rather than reusing the price cue.
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "clock.badge.exclamationmark").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                            Text("⚠︎ Analysis over 4h old — re-scan for a current read.")
                                .font(.system(size: fontCaveat)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityHidden(true)  // folded into orderLabel above so VoiceOver reads it once
                    }
                    if let stop = idea.advice.stopPrice, let acct = StockSageInput.positiveAmount(sizerAccount),
                       let rp = StockSageInput.percent(sizerRiskPct),
                       let ps = sizedPosition(account: acct, riskFraction: rp / 100, symbol: idea.symbol, entry: idea.price, stop: stop) {
                        Text("Size it now: \(StockSagePositionSizer.summaryLine(ps, riskPct: rp, symbol: idea.symbol, pctOverride: pctOfAccountUSD(ps, symbol: idea.symbol, account: acct)))"
                             + (cardGate?.decision == .blocked ? " — gate: do NOT trade at this risk %" : ""))
                            .font(.system(size: fontCaveat, weight: .medium))
                            .foregroundStyle(cardGate?.decision == .blocked ? DS.Palette.dangerSoft
                                             : (pctOfAccountUSD(ps, symbol: idea.symbol, account: acct) > 100 || ps.shares == 0 ? DS.Palette.warningSoft : DS.Palette.successSoft))    
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(MoneyVelocityCopy.bestOpportunity + tomTiltDisclosureSuffix + crownDivergenceSuffix)
                        .font(.system(size: fontCaveat)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Bezel.cardFill, in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(DS.Palette.accent.opacity(0.35), lineWidth: 1))
            }
            .buttonStyle(LuxPressStyle())
            .accessibilityLabel(orderLabel)
            let actionLayout = workspaceTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(spacing: 12))
            actionLayout {
                if isLoggableIdea(idea.advice.action) {
                    Button { prefillTradeFromIdea(idea) } label: {
                        Label("Log trade", systemImage: "square.and.pencil").font(.callout)
                    }
                    .buttonStyle(.bordered).controlSize(.large).tint(DS.Palette.accentText)
                    .help("Prefill the journal's add-trade form (Portfolio section) with this idea's entry, stop, and target, including the planned entry — enter the fill you actually get and it feeds your calibration and execution-cost (slippage) measurement. Recording a decision, not endorsing it.")
                    .accessibilityIdentifier("journal.log.bestOpportunity")
                }
                Button {
                    let plan = StockSageTodayPlan.build(
                        idea: idea, ev: ev,
                        account: StockSageInput.positiveAmount(sizerAccount),
                        riskFraction: StockSageInput.percent(sizerRiskPct).map { $0 / 100 },
                        daysToEarnings: store.earnings[idea.symbol.uppercased()]?.daysUntil,
                        isSample: store.isSampleData,
                        // TODAY-PARITY: same held-position awareness rankedActions/the ideas
                        // board's Held chip already carry — display-only.
                        positions: portfolio.positions,
                        // Round-H: flags a cache-stale price in the copied plan itself.
                        priceAsOf: idea.priceAsOf,
                        fxRatesToUSD: sizingFXRates(for: [idea.symbol]),
                        analysisStale: analysisStaleOnly, calibration: store.convictionCalibration)
                                        PlatformClipboard.copy(plan)
                } label: {
                    Label("Copy plan", systemImage: "checklist").font(.callout)
                }
                .buttonStyle(.bordered).controlSize(.large).tint(DS.Palette.accentText)
                .help("Copy a checklist — best bet, the pre-trade gate verdict, and the size — to the clipboard. Estimates, not advice.")
            }
            }
        }
    }

    // Capital allocation — turns the whole ranked board into a concrete "how much in each"
    // plan via StockSageCapitalAllocator (half-Kelly, edge-weighted, heat-capped). Fed the
    // real board (store.ideas) and the user's editable account. Hidden until there's an
    // account AND at least one fundable position — never a manufactured plan.
    @ViewBuilder private var capitalAllocationCard: some View {
        if let acct = StockSageInput.positiveAmount(sizerAccount) {
            let strategyRaw = UserDefaults.standard.string(forKey: "stocksage.allocStrategy") ?? "greedyKnapsack"
            let strategy = StockSageCapitalAllocator.AllocationStrategy(rawValue: strategyRaw) ?? .greedyKnapsack
            let plan = StockSageCapitalAllocator.allocate(ideas: store.ideas, account: acct, calibration: store.convictionCalibration, regime: store.regime,
                                                          fxRatesToUSD: sizingFXRates(for: store.ideas.map(\.symbol)),
                                                          strategy: strategy)
            if !plan.unpricedSymbols.isEmpty {
                Text("Allocation incomplete — no valid FX rate for: \(plan.unpricedSymbols.joined(separator: ", ")). These symbols were not sized; refresh FX before preparing orders.")
                    .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if plan.positions.isEmpty, plan.fundableCandidateCount > 0 {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                    Text(Self.emptyPlanSentence(fundableCandidateCount: plan.fundableCandidateCount,
                                                truncatedForHeat: plan.truncatedForHeat.count,
                                                maxHeat: plan.maxHeat, account: acct))
                        .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                }
                .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(DS.Palette.accent.opacity(0.30), lineWidth: 1))
                .accessibilityElement(children: .combine)
            }
            if !plan.positions.isEmpty {
                let heatColor: Color = plan.totalHeat > plan.maxHeat * 0.75 ? DS.Palette.warningSoft : DS.Palette.successSoft
                // 5.2: hoisted out of the header HStack below — this body carries a documented
                // type-checker budget, so the new chip must not add an expression inside it.
                let capCutLabel = plan.truncatedForHeat.isEmpty ? nil : "\(plan.truncatedForHeat.count) not funded"
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: DS.Space.sm) {
                        Image(systemName: "chart.pie.fill").font(.system(size: mvFont13)).foregroundStyle(DS.Palette.accentText)
                        Text("Deploy capital — allocation plan").font(.system(size: mvFont12, weight: .bold)).foregroundStyle(.white)
                        Spacer()
                        calibrationChip    
                        ideaMetric("Planned heat", String(format: "%.1f%% of %.0f%% cap", plan.totalHeat * 100, plan.maxHeat * 100), color: heatColor)
                        if plan.scaleApplied < 1 {
                            ideaMetric("Cap scale", String(format: "%.0f%%", plan.scaleApplied * 100), color: DS.Palette.warningSoft)
                        } else if let capCutLabel {
                            // 5.2: knapsack mode does NOT scale — it DROPS names at the cap, so
                            // `scaleApplied` stays 1 and this header was indistinguishable from an
                            // unconstrained plan. Mutually exclusive with "Cap scale".
                            ideaMetric("Cap cut", capCutLabel, color: DS.Palette.warningSoft)
                        }
                    }
                    // Honesty-disclosure gap fix: the allocator's regime step silently no-ops when
                    // regime is nil (intentional graceful-degradation — see allocate()'s
                    // `regime.map { ... } ?? k.suggestedFraction`), and its own caveat only mentions
                    // regime sizing when a regime IS present. An ungauged/stale plan otherwise ships
                    // with NO on-screen signal that it is carrying zero risk-off/on brake.
                    if Self.regimeWarningNeeded(regime: store.regime, isStale: store.regimeIsStale) {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                            Text("⚠︎ Regime not gauged — this plan applies no risk-off/on brake; tap Gauge for a plan sized to the tape.")
                                .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    ForEach(plan.positions) { p in
                        deployPositionRow(p, planAccount: plan.account)
                    }
                    let eb = plan.positions.count >= 2 ? Self.deployEffectiveBets(positions: plan.positions, ideas: store.ideas) : nil
                    if let eb {
                        Text(Self.effectiveBetsCaption(eb))
                            .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            .explain("Kish/design-effect: n_eff = N ÷ (1 + (N−1)·ρ̄); ρ̄ = mean pairwise correlation of the plan's positions over their shared \(eb.windowBars)-return recent window (spark-derived) — the same series the plan's correlation de-weighting reads. Sparks are downsampled (~2-day points); cross-calendar pairs understate co-movement, so treat n_eff as an OPTIMISTIC upper bound. Correlations are regime-dependent and rise in crashes (US average pairwise ~0.30–0.40 normal → >0.80 in 2008, ~0.75 Feb–Mar 2020) — a calm-window n_eff overstates crisis diversification. RESEARCH_2026-07-03_weekly_concentration.md §3b.")
                    }
                    // D2 (rotation-3 triage): per-position price-freshness lookup, reused by both
                    // the visible one-line note and the copy-plan export below — AllocatedPosition
                    // carries no priceAsOf of its own, so resolve it via the matching board idea
                    // (same symbol join `deployEffectiveBets` already does).
                    let ideaBySymbol = Dictionary(store.ideas.map { ($0.symbol, $0) }, uniquingKeysWith: { a, _ in a })
                    let staleDeploySymbols = plan.positions.filter {
                        MarketsView.staleAsOfPrice(ideaBySymbol[$0.symbol]?.priceAsOf, now: Date()) != nil
                    }
                    if !staleDeploySymbols.isEmpty {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "clock.badge.exclamationmark").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                            Text("⚠︎ \(staleDeploySymbols.count) position\(staleDeploySymbols.count == 1 ? "" : "s") priced off a prior-day close — not live; re-price before ordering.")
                                .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    HStack(spacing: 6) {
                        Spacer()
                        Button {
                            let now = Date()
                            var lines = ["Capital allocation — \(String(format: "$%.0f", plan.account)) account, heat \(String(format: "%.1f%%", plan.totalHeat * 100)) (cap \(String(format: "%.0f%%", plan.maxHeat * 100)))."]
                                + plan.positions.map { p in
                                    StockSageTradePlan.allocationLine(p, priceAsOf: ideaBySymbol[p.symbol]?.priceAsOf,
                                                                     isSample: store.isSampleData, now: now)
                                }
                                + (eb.map { [Self.effectiveBetsCaption($0)] } ?? [])
                                + [plan.caveat]
                                + (plan.unpricedSymbols.isEmpty ? [] : ["⚠ No valid FX rate — not sized: " + plan.unpricedSymbols.joined(separator: ", ")])
                                + (Self.regimeWarningNeeded(regime: store.regime, isStale: store.regimeIsStale)
                                   ? ["⚠︎ Regime not gauged — this plan applies no risk-off/on brake; tap Gauge for a plan sized to the tape."]
                                   : [])
                            // D2: the copied allocation plan is a placeable order list — it must
                            // carry the same SAMPLE-data warning the board banner shows (mirrors
                            // StockSageTodayPlan.build/copyAllText's identical prepend).
                            if store.isSampleData {
                                lines.insert("⚠ SAMPLE DATA — illustrative prices, NOT live quotes. Re-price before any order.", at: 0)
                            }
                                                        PlatformClipboard.copy(lines.joined(separator: "\n"))
                        } label: {
                            Label("Copy allocation plan", systemImage: "doc.on.doc").font(.system(size: mvFont9, weight: .medium))
                        }
                        .buttonStyle(.plain).foregroundStyle(DS.Palette.accentText)
                        .help("Copy the half-Kelly, heat-capped allocation across the board to the clipboard. Estimates, not advice.")
                    }
                    Text(plan.caveat)
                        .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    let deployTotal = deployPlanTotalUSD(plan)
                    if deployTotal.usd > plan.account {
                        Text(String(format: "⚠︎ Deploying the FULL plan needs ≈$%.0f of notional on a $%.0f account (%.0f%%) — deploy partially or with margin; each line still risks only its stated %% at its stop.%@",
                                    deployTotal.usd, plan.account,
                                    deployTotal.usd / plan.account * 100,
                                    deployTotal.untracked > 0 ? " (\(deployTotal.untracked) non-USD position\(deployTotal.untracked == 1 ? "" : "s") excluded from this total — no tracked FX rate.)" : ""))
                            .font(.system(size: mvFont9, weight: .medium)).foregroundStyle(DS.Palette.warningSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(DS.Palette.accent.opacity(0.30), lineWidth: 1))
            }
        }
    }

    // Money-velocity summary — one-glance header (best bet · fastest · est. weekly R),
    // visible across every section. Tappable to the best opportunity's plan.
    // Honesty: the per-card Size% already uses the calibrated win-prob (buildIdeas re-sizes on the
    // fitted calibration when one exists, else the conservative linear prior). The "Deploy capital"
    // plan layers on top: regime sizing bias, per-symbol vol-regime brake, correlation de-weighting,
    // and the total-heat cap — those are the genuine additions the Deploy plan makes.
    /// One Deploy-capital position row — extracted (VO walk 2026-07-09) so the row can be ONE
    /// combined, self-identifying VoiceOver stop: the "⚠︎ exceeds account" chip was a bare
    /// floating stop whose row attribution was only inferable from linear order.
    /// F7 (audit 2026-07-12): the deploy plan's total capital requirement, FX-converted to the USD
    /// account currency. Each position's notional is in its own currency, so a raw sum across
    /// SAR/USD/pence is meaningless; this converts each (pence-normalized × rate) and reports how many
    /// positions had no tracked FX rate (excluded from the sum rather than added 1:1). Pure.
    /// F3 review fix (2026-07-16): converts via `usdAmount` (the shared fxRateToUSD RESOLVER) —
    /// the portfolio-only dict lacked SAR on an empty book, so this total EXCLUDED the very `.SR`
    /// position the card had just FX-sized and called it "untracked". Same exclusion semantics;
    /// "untracked" now means genuinely no rate anywhere.
    private func deployPlanTotalUSD(_ plan: CapitalAllocation) -> (usd: Double, untracked: Int) {
        var usd = 0.0, untracked = 0
        for pos in plan.positions {
            if let v = usdAmount(pos.notional, symbol: pos.symbol) { usd += v } else { untracked += 1 }
        }
        return (usd, untracked)
    }

    @ViewBuilder private func deployPositionRow(_ p: AllocatedPosition, planAccount: Double) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { deployPositionMetrics(p, planAccount: planAccount) }
            VStack(alignment: .leading, spacing: IdeaSpace.stack) {
                HStack(spacing: 12) {
                    Text(p.symbol).font(.system(size: mvFont13, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        .frame(width: 64, alignment: .leading)
                    ideaMetric("Risk", String(format: "%.2f%%", p.riskFraction * 100))
                    ideaMetric("Shares", "\(p.shares)")
                }
                HStack(spacing: 12) {
                    ideaMetric("At risk", StockSageCurrency.approxAmount(p.dollarsAtRisk, symbol: p.symbol), color: DS.Palette.warningSoft)
                    ideaMetric("Notional", StockSageCurrency.approxAmount(p.notional, symbol: p.symbol))
                    ideaMetric("Est. EV", String(format: "%+.2fR (gross)", p.evR), color: DS.Palette.successSoft)
                        .help(StockSageGlossary.explain(.ev))
                    let notionalUSD = usdAmount(p.notional, symbol: p.symbol) ?? p.notional
                    if notionalUSD > planAccount {
                        Text("⚠︎ exceeds account")
                            .font(.system(size: mvFont9, weight: .semibold)).foregroundStyle(DS.Palette.warningSoft)
                            .lineLimit(1).fixedSize()
                            .help("This position's notional is larger than the whole account — placing it needs margin or a partial fill. The risk% column still describes only the loss at the stop, not the capital required.")
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Verbatim content of the pre-UI#3 single-row `deployPositionRow` — the ViewThatFits
    /// fallback that keeps macOS byte-identical.
    @ViewBuilder
    private func deployPositionMetrics(_ p: AllocatedPosition, planAccount: Double) -> some View {
        Text(p.symbol).font(.system(size: mvFont13, weight: .bold, design: .rounded)).foregroundStyle(.white)
            .frame(width: 64, alignment: .leading)
        ideaMetric("Risk", String(format: "%.2f%%", p.riskFraction * 100))
        ideaMetric("Shares", "\(p.shares)")
        ideaMetric("At risk", StockSageCurrency.approxAmount(p.dollarsAtRisk, symbol: p.symbol), color: DS.Palette.warningSoft)
        ideaMetric("Notional", StockSageCurrency.approxAmount(p.notional, symbol: p.symbol))
        ideaMetric("Est. EV", String(format: "%+.2fR (gross)", p.evR), color: DS.Palette.successSoft)
            .help(StockSageGlossary.explain(.ev))
        let notionalUSD = usdAmount(p.notional, symbol: p.symbol) ?? p.notional
        if notionalUSD > planAccount {
            Text("⚠︎ exceeds account")
                .font(.system(size: mvFont9, weight: .semibold)).foregroundStyle(DS.Palette.warningSoft)
                .lineLimit(1).fixedSize()
                .help("This position's notional is larger than the whole account — placing it needs margin or a partial fill. The risk% column still describes only the loss at the stop, not the capital required.")
        }
        Spacer(minLength: 0)
    }

    private static let sizeMetricHelp = "Size uses the calibrated win-prob when a journal or backtest calibration is fitted (the same win-rate shown in the EV chip), or the conservative ~\(StockSageExpectedValue.assumedWinBandLabel) prior otherwise. The ‘Deploy capital’ plan is the PORTFOLIO-level size — act on it when allocating the whole book (it layers regime sizing bias → vol-targeting shrink → per-symbol vol-regime brake → correlation de-weighting → heat cap); this per-card Size answers the SINGLE-trade question at your flat risk %."

    private func calibrationChipHelp(_ cal: StockSageConvictionCalibration) -> String {
        guard store.convictionCalibrationIsFromBacktest,
              let snap = store.persistedCalibrationSnapshot,
              cal.method != .identity else { return cal.chipHelp }
        return cal.chipHelp + " Fit from \(snap.source) · data as of \(snap.fittedAt.formatted(date: .abbreviated, time: .omitted)) · n=\(snap.sampleCount)"
    }

    /// Rules-agreement rendered as 1-5 rather than a spurious percentage (external-report
    /// item 12). Bands are even fifths of the 0...1 score; the label says "level N of 5" so it
    /// can never be misread as a probability. Values outside 0...1 clamp rather than crash.
    nonisolated static func ordinalStrengthLabel(_ confidence: Double) -> String {
        let level = ordinalStrengthLevel(confidence)
        return "\(level)/5"
    }

    nonisolated static func sessionChangeAccessibilitySummary(_ change: Double?, isNew: Bool) -> String {
        if isNew { return "newly listed, not yet evaluated" }
        guard let change else { return "previous close pending" }
        return String(format: "%+.1f percent", change)
    }

    nonisolated static func signalAccessibilitySummary(_ signal: StockSageSignal?) -> String {
        guard let signal else { return "rules signal none" }
        let label = "rules signal \(signal.recommendation.rawValue)"
        guard signal.recommendation != .hold else { return label }
        return label + ", strength level \(ordinalStrengthLevel(signal.confidence)) of 5, not a win probability"
    }

    /// 1...5 band for a 0...1 score. 0.0-0.2 -> 1, 0.2-0.4 -> 2, 0.4-0.6 -> 3, 0.6-0.8 -> 4,
    /// 0.8-1.0 -> 5 (upper edge inclusive at the top band only).
    nonisolated static func ordinalStrengthLevel(_ confidence: Double) -> Int {
        // NaN/inf must clamp to the WEAKEST level, never the strongest. Swift's min/max return
        // the non-NaN operand, so a naive clamp turned NaN into 5/5 — an invalid score reading
        // as maximum conviction. (Caught by this file's own test before it shipped.)
        guard confidence.isFinite else { return 1 }
        let c = Swift.max(0, Swift.min(1, confidence))
        return Swift.min(5, Int(c * 5) + 1)
    }

    @ViewBuilder private var calibrationChip: some View {
        if let cal = store.convictionCalibration {
            let assumed = cal.method == .identity
            calibrationChipChrome(assumed: assumed) {
                Label(cal.chipTitle, systemImage: assumed ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                    .font(.system(size: fontChipLabel, weight: .semibold))
                    .foregroundStyle(assumed ? DS.Palette.warningSoft : DS.Palette.successSoft)
                    .explain(calibrationChipHelp(cal))
            }
        } else {
            calibrationChipChrome(assumed: true) {
                Label("win% assumed", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: fontChipLabel, weight: .semibold)).foregroundStyle(DS.Palette.warningSoft)
                    .explain("Win-rate uses a cautious hand-set band (\(StockSageExpectedValue.assumedWinBandLabel)), not measured rates — run the Strategy backtest to calibrate.")
            }
        }
    }

    @ViewBuilder private func whyThisRankSection(_ idea: StockSageIdea) -> some View {
        if ideaSort == .ev,
           let exp = StockSageExpectedValue.rankExplanation(for: idea, regime: store.regime,
                                                            earnings: store.earnings, liquidity: store.liquidity,
                                                            seasonality: store.seasonality,
                                                            calibration: store.convictionCalibration),
           !exp.activeAdjustments.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text("Why this rank")
                    .font(.system(size: fontChipLabel, weight: .semibold)).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                // The base EV rank key, then each adjustment that ACTUALLY moved it — the same terms
                // rankByEV sums. A boost reads green, a demotion reads amber; magnitudes are the raw
                // rank-key deltas (not returns), so they're labeled as ranking weight, not P&L.
                Text("Ranked on estimated EV, then adjusted:")
                    .font(.caption2).foregroundStyle(.secondary)
                ForEach(Array(exp.activeAdjustments.enumerated()), id: \.offset) { _, adj in
                    HStack(spacing: 5) {
                        Image(systemName: adj.delta >= 0 ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                            .font(.system(size: mvFont9)).foregroundStyle(adj.delta >= 0 ? DS.Palette.successSoft : DS.Palette.warningSoft)
                        Text("\(adj.delta >= 0 ? "Boosted" : "Demoted") — \(adj.label)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text("These are ranking weights (why it sorts where it does), not returns. The rank orders by estimated payoff — it doesn't predict it.")
                    .font(.system(size: mvFont9)).foregroundStyle(.secondary.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 2)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Why this rank. Ranked on estimated EV, then adjusted: "
                + exp.activeAdjustments.map { "\($0.delta >= 0 ? "boosted" : "demoted") by \($0.label)" }.joined(separator: ", "))
        }
    }

    // Preattentive assumed-vs-measured chrome for calibrationChip (Gemini UI-wave #6, LOW risk).
    // Keyed on the SAME `assumed` condition the icon/color already use — one condition, two
    // encodings, no new semantic tier. No DS chip-stroke token existed to extend, so values are
    // inline: dashed capsule stroke for assumed, solid for measured; both at reduced opacity so
    // this stays a chip accent, not a banner.
    @ViewBuilder
    private func calibrationChipChrome<Content: View>(assumed: Bool, @ViewBuilder content: () -> Content) -> some View {
        let strokeColor = (assumed ? DS.Palette.warningSoft : DS.Palette.successSoft)
            .opacity(assumed ? 0.55 : 0.8)
        content()
            .opacity(assumed ? 0.85 : 1.0)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule().strokeBorder(
                    strokeColor,
                    style: StrokeStyle(lineWidth: 1, dash: assumed ? [3, 2] : [])
                )
            )
    }

    @ViewBuilder private func holdingOverlapRow(_ idea: StockSageIdea) -> some View {
        let up = idea.symbol.uppercased()
        if let candidateReturns = store.precheckDatedReturns[up], !portfolio.positions.isEmpty {
            let held = portfolio.positions.map { p -> (symbol: String, returns: [(date: Date, ret: Double)]) in
                // Unfetched holdings are passed EMPTY so overlapsDated tallies them as unchecked,
                // rather than being dropped here and silently shrinking the book.
                (p.symbol, store.precheckDatedReturns[p.symbol.uppercased()] ?? [])
            }
            let result = StockSageHoldingOverlap.overlapsDated(candidate: idea.symbol,
                                                               candidateReturns: candidateReturns,
                                                               held: held)
            if let result, let warning = StockSageHoldingOverlap.warning(for: result.overlaps,
                                                                        skipped: result.skipped) {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                    Text(warning)
                        .font(.system(size: mvFont10)).foregroundStyle(DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private func insiderRow() -> some View {
        if detailEvidence.insiderLoading {
            Text("Checking SEC filings…").font(.caption).foregroundStyle(.secondary)
        } else if let summary = detailEvidence.insiderSummary {
            VStack(alignment: .leading, spacing: 8) {
                let buys = summary.discretionary.filter { $0.code == .openMarketPurchase }.count
                Text("Public insider filings · \(buys) P purchases, \(summary.discretionary.count - buys) S sales")
                    .font(.callout.weight(.semibold))
                Text(summary.coverageDescription).font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("Inspect reported transactions · \(summary.discretionary.count)") {
                    ForEach(Array(summary.discretionary.enumerated()), id: \.offset) { _, transaction in
                        VStack(alignment: .leading, spacing: 4) {
                            if let url = transaction.documentURL {
                                Link(transaction.insiderName, destination: url)
                            } else { Text(transaction.insiderName).fontWeight(.semibold) }
                            Text(transaction.evidenceDescription).font(.caption)
                            if let price = transaction.pricePerShare {
                                Text("Reported price per share: \(price.formatted(.number))").font(.caption)
                            }
                        }.padding(.vertical, 4)
                    }
                }
                Text(StockSageInsider.caveat).font(.caption).foregroundStyle(.secondary)
            }.fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Insider evidence unavailable or not checked for this symbol.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func writeWidgetSnapshot() {
        #if os(iOS)
        guard let asOf = store.ideasUpdated else { return }
        let best = StockSageExpectedValue.bestOpportunity(
            store.ideas, regime: store.regime, earnings: store.earnings,
            liquidity: store.liquidity, seasonality: store.seasonality,
            calibration: store.convictionCalibration)
        let bookIsKnown = paperStore.hasLoadedRecords && paperStore.lastError == nil
        let heatPct: Double? = bookIsKnown ? parsedAccount.flatMap { acct in
            StockSagePortfolioHeat.compute(openTrades: portfolioHeatLegs(paperStore.open),
                                           accountSize: acct).map { $0.heatPct * 100 }
        } : nil
        StockSageWidgetSnapshot(
            asOf: asOf,
            bestSymbol: best?.idea.symbol,
            bestAction: best.map { "Rules: " + $0.idea.advice.action.rawValue },
            bestStrength: best.map { Self.ordinalStrengthLevel($0.idea.advice.conviction) },
            openPositions: bookIsKnown ? paperStore.open.count : nil,
            portfolioHeatPct: heatPct,
            heatCapPct: 8,
            forwardCloses: bookIsKnown ? paperStore.closed.compactMap(\.realizedR).count : nil,
            forwardNeeded: 4,
            isSampleData: store.isSampleData,
            isCachedData: store.loadedFromCache
        ).save()
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    @ViewBuilder private func disclosureRow() -> some View {
        if detailEvidence.disclosuresLoading {
            Text("Checking SEC filings…").font(.system(size: mvFont9)).foregroundStyle(.secondary)
        } else if let latest = detailEvidence.disclosures.first {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text.fill")
                        .font(.system(size: mvFont10)).foregroundStyle(DS.Palette.accentText)
                    Text("8-K filed\(StockSageDisclosureService.publicFor(latest).map { " \($0)" } ?? "")")
                        .font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.white)
                    if detailEvidence.disclosures.count > 1 {
                        Text("+\(detailEvidence.disclosures.count - 1) more")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                // The item codes ARE the news. "Item 2.02" means nothing to a person; "Results of
                // operations and financial condition" is the same fact in words they can act on.
                // Codes outside the taxonomy pass through unlabelled rather than being guessed at.
                if !latest.itemDescriptions.isEmpty {
                    Text(latest.itemDescriptions.joined(separator: " · "))
                        .font(.system(size: mvFont9)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(StockSageDisclosureService.caveat)
                    .font(.system(size: mvFont9)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if let observation = detailEvidence.filingsObservation {
            VStack(alignment: .leading, spacing: 4) {
                switch observation.outcome {
                case .answered:
                    Text("No matching 8-K in the returned SEC submissions page.")
                case .unavailable(let failure):
                    Text("SEC evidence unavailable: " + failure.message)
                }
                Text("Checked \(observation.checkedAt.formatted(date: .abbreviated, time: .standard))")
            }.font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("SEC filings have not been checked.").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var forwardProgressStrip: some View {
        let closedWithR = paperStore.closed.compactMap(\.realizedR).count
        let needed = 4
        if !paperStore.hasLoadedRecords {
            Text(paperStore.lastError ?? "Paper history unavailable; forward progress cannot be verified.")
                .font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, DS.Space.lg).padding(.vertical, DS.Space.sm)
        } else if closedWithR < needed {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "flask.fill")
                    .font(.system(size: mvFont12)).foregroundStyle(DS.Palette.accentText)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Forward test: \(closedWithR) of \(needed) closes toward a first edge reading")
                        .font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                    // Progress is by RESOLVED TRADES, never elapsed time — the distinction the
                    // whole experiment rests on.
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.10))
                            Capsule().fill(DS.Palette.accent)
                                .frame(width: geo.size.width * min(1, Double(closedWithR) / Double(needed)))
                        }
                    }
                    .frame(height: 4)
                    Text("\(paperStore.open.count) open · closes land when a scan's new bars cross a stop, target or time-stop. Performance decides, not time.")
                        .font(.system(size: mvFont9)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, DS.Space.lg).padding(.vertical, DS.Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .fill(DS.Palette.surfaceAlt))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Forward test progress: \(closedWithR) of \(needed) closes toward a first edge reading")
        }
    }

    @ViewBuilder private var catalystCard: some View {
        let hits = Array(store.catalysts.prefix(3))
        if !hits.isEmpty {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack(spacing: DS.Space.sm) {
                    Image(systemName: "bolt.horizontal.circle.fill")
                        .font(.system(size: mvFont18)).foregroundStyle(DS.Palette.accentText)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Volume-confirmed moves")
                            .font(.system(size: fontCardTitle, weight: .semibold)).foregroundStyle(.white)
                        // iPhone renders the definition below the row at full width.
                        #if !os(iOS)
                        Text("Unusual volume AND an unusual move on the same bar.")
                            .font(.system(size: mvFont11)).foregroundStyle(.secondary)
                        #endif
                    }
                    Spacer(minLength: 0)
                    Text("unvalidated")
                        .font(.system(size: fontChipLabel, weight: .semibold))
                        .foregroundStyle(DS.Palette.warningSoft)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().strokeBorder(DS.Palette.warningSoft.opacity(0.55),
                                                           style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                }
                // iPhone: definition at FULL card width — sharing the row with the
                // "unvalidated" chip wrapped it onto two ragged lines.
                #if os(iOS)
                Text("Unusual volume AND an unusual move on the same bar.")
                    .font(.system(size: mvFont11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                #endif
                ForEach(hits, id: \.symbol) { c in
                    HStack(spacing: DS.Space.sm) {
                        Text(c.symbol)
                            .font(.system(size: mvFont13, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text(String(format: "%.1f× volume", c.rvol))
                            .font(.caption2).foregroundStyle(.secondary)
                        Text(String(format: "%+.1f%%", c.priceChangePct))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Self.signedMetricColor(positive: c.priceChangePct >= 0))
                        // `== true` and a separate unknown chip: nil means the ADV was never
                        // measured for this name (the whole-board path passes none), and silence
                        // would read as "checked, it is information".
                        if c.likelyMechanicalFlow == true {
                            Text("index flow?")
                                .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft)
                        } else if c.likelyMechanicalFlow == nil {
                            Text("ADV n/a")
                                .font(.system(size: mvFont9)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Text(c.tier.rawValue).font(.system(size: mvFont9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .touchHitArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if let idea = store.ideas.first(where: { $0.symbol.caseInsensitiveCompare(c.symbol) == .orderedSame }) {
                            selectedIdea = idea
                        }
                    }
                }
                explainer("A spike marks a takeover and a collapse alike — direction here is description, not a forecast.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(DS.Space.lg)
            .background(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .fill(DS.Palette.surfaceAlt))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
        }
    }

    @ViewBuilder private var moneyVelocityCard: some View {
        let rawSummary = StockSageExpectedValue.summary(store.ideas, trades: journal.trades, fraction: parsedRiskFraction ?? 0.01, holds: velocityHolds, regime: store.regime, earnings: store.earnings, liquidity: store.liquidity, seasonality: store.seasonality, calibration: store.convictionCalibration)
        let riskFrac = parsedRiskFraction
        let s = riskFrac != nil ? rawSummary : MoneyVelocitySummary(
            bestSymbol: rawSummary.bestSymbol, bestEV: rawSummary.bestEV,
            fastestSymbol: rawSummary.fastestSymbol, fastestVelocity: rawSummary.fastestVelocity,
            weeklyR: rawSummary.weeklyR, weeklyRNet: rawSummary.weeklyRNet,
            weeklyRGrossSameBasket: rawSummary.weeklyRGrossSameBasket,
            weeklyTopCount: rawSummary.weeklyTopCount)
        // Whether a Brake WOULD have shown had risk % been set — gates the explicit nil-state below.
        let hadBrakeContent = rawSummary.worstRunLosses != nil
        let velocityLane = StockSageExpectedValue.fastLane(store.ideas, holds: velocityHolds, calibration: store.convictionCalibration, earnings: store.earnings, liquidity: store.liquidity)
        // PERF-MVCARD: computed once, reused at both the visual warning below and the a11y-label
        // closure that folds it in — was computed twice (byte-identical args) per render.
        let conc = StockSageExpectedValue.fastLaneConcentration(store.ideas, holds: velocityHolds, calibration: store.convictionCalibration, earnings: store.earnings, liquidity: store.liquidity)
        let firstScanCaption = Self.firstScanProgressCaption(isLoadingIdeas: store.isLoadingIdeas, ideasUpdated: store.ideasUpdated, progress: store.ideasProgress)
        if let error = velocityHistory.lastError {
            Text(error).font(.caption).foregroundStyle(DS.Palette.warningSoft)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("velocity.history.error")
        }
        if s.hasContent {
            VStack(alignment: .leading, spacing: 6) {
            Button {
                if let best = StockSageExpectedValue.bestOpportunity(store.ideas, regime: store.regime, earnings: store.earnings, liquidity: store.liquidity, seasonality: store.seasonality, calibration: store.convictionCalibration) { selectedIdea = best.idea }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.fill").font(.system(size: mvFont12)).foregroundStyle(DS.Palette.accentText)
                        Text("Money velocity — fastest moves now").font(.system(size: mvFont11, weight: .bold)).foregroundStyle(.white)
                        Spacer()
                        calibrationChip   // measured (n) vs assumed — qualifies the EV/$ numbers below
                    }
                    if let firstScanCaption {
                        Text(firstScanCaption)
                            .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            .accessibilityHidden(true)
                    }
                    HStack(alignment: .top, spacing: DS.Space.lg) {
                        if let sym = s.bestSymbol, let ev = s.bestEV {
                            VStack(alignment: .leading, spacing: 2) {
                                // T10 (rotation-3 triage): "+0.45R EV (gross)" read as a labeled
                                // R figure with EV as a tag; "Est. EV +0.45R (gross)" matches
                                // every other EV surface (bestOpportunityCard's "Est. EV" metric,
                                // the idea card's EV chip) — the last unlabeled EV in the app.
                                ideaMetric("Best now", sym, sub: String(format: "Est. EV %+.2fR (gross)", ev))
                                    .help(MoneyVelocityCopy.bestOpportunity + tomTiltDisclosureSuffix)
                                if let ep = store.earnings[sym.uppercased()], ep.isWarning {
                                    let badge = ep.severity == .imminent ? "⚠︎ earnings ~\(ep.daysUntil)d" : "earnings ~\(ep.daysUntil)d"
                                    Text(badge).font(.system(size: mvFont8))
                                        .foregroundStyle(ep.severity == .imminent ? DS.Palette.dangerSoft : .secondary)
                                }
                            }
                        }
                        if let sym = s.fastestSymbol, let v = s.fastestVelocity {
                            VStack(alignment: .leading, spacing: 2) {
                                ideaMetric("Fastest", sym, sub: String(format: "%+.2fR/day net", v))
                                if let ep = store.earnings[sym.uppercased()], ep.isWarning {
                                    let badge = ep.severity == .imminent ? "⚠︎ earnings ~\(ep.daysUntil)d" : "earnings ~\(ep.daysUntil)d"
                                    Text(badge).font(.system(size: mvFont8))
                                        .foregroundStyle(ep.severity == .imminent ? DS.Palette.dangerSoft : .secondary)
                                }
                            }
                        }
                        if let netWk = s.weeklyRNet {
                            ideaMetric("Est./week", String(format: "%+.1fR", netWk), sub: "net of est. costs, top \(s.weeklyTopCount ?? 3)", subColor: .secondary)
                                .help(weeklyGrossHelp(String(format: "1R = the amount you risk on one trade (entry→stop distance × size). Net of estimated costs — sums the top fast-lane NET velocities%@. It can include ideas the net-cost floor demotes on the boards; the 'Fastest' pick excludes them. An estimate, not income.", s.weeklyRGrossSameBasket.map { String(format: " (gross %+.1fR before costs)", $0) } ?? ""), netFigure: true))
                        } else if let wk = s.weeklyR {
                            // Fallback when the net figure can't be formed: the labeled gross
                            // (F03/F44's original disposition) — never a fabricated net.
                            ideaMetric("Est./week", String(format: "%+.1fR", wk), sub: "gross, if you run top \(s.weeklyTopCount ?? 3)", subColor: .secondary)
                                .help(weeklyGrossHelp("Gross, before costs — sums the top fast-lane GROSS velocities. It can include ideas the net-cost floor demotes on the boards; the 'Fastest' pick excludes them. An estimate, not income."))
                        }
                        Spacer(minLength: 0)
                    }
                    // PERF-MVCARD: expectedWeeklyDollars's body is exactly `wkR * account * riskFraction`
                    // once its guards pass — `s.weeklyR` IS that wkR by construction (summary()'s own
                    // weeklyR field is expectedWeeklyR(ideas, tradingDaysForLane(ideas, holds, calibration),
                    // holds, calibration), called here with the same ideas/holds/calibration), so this
                    // avoids a second full fastLane + fastLaneConcentration recompute.
                    if let wk = s.weeklyRNet ?? s.weeklyR, let acct = StockSageInput.positiveAmount(sizerAccount), let rp = StockSageInput.percent(sizerRiskPct) {
                        let usd = wk * acct * (rp / 100)
                        // Sign from the value (matches the %+.1fR headline): a net-cost-demoted
                        // lane can sum to a negative weekly $, which "+$" would render "+$-42".
                        Text(String(format: "≈ %@$%.0f/week at $%.0f acct, %.1f%% risk — %@", usd < 0 ? "-" : "+", abs(usd), acct, rp, s.weeklyRNet != nil ? MoneyVelocityCopy.weeklyDollarsNet : MoneyVelocityCopy.weeklyDollars))
                            .font(.system(size: mvFont9, weight: .medium))
                            .foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)   // neutral: an estimate, not a realized gain
                            .help((s.weeklyRNet != nil ? "Net of est. costs — weekly R × the dollar value of 1R. " : "Gross, before costs — weekly R × the dollar value of 1R. ") + "Can include ideas the net-cost floor demotes on the boards; the 'Fastest' pick excludes them. NOT income.")
                        if StockSageExpectedValue.weeklyDollarsIncludesUnfundableRow(lane: velocityLane, account: acct, riskFraction: rp / 100, fxRatesToUSD: sizingFXRates(for: velocityLane.map(\.symbol))) {
                            Text("⚠︎ At least one top setup cannot be sized (including missing FX) or is below the 1-share minimum — the $/week figure is not a placeable plan. See 'Size it now' on each idea.")
                                .font(.system(size: fontCaveat)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let d = velocityHistory.lastDelta, abs(d) >= 0.05 {
                        Text(String(format: "Since last session: gross weekly-R %@ %.1fR — %@", d >= 0 ? "↑" : "↓", abs(d), MoneyVelocityCopy.ownHistory))
                            .font(.system(size: mvFont8))
                            .foregroundStyle(d >= 0 ? DS.Palette.successSoft : DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    }
                    // 5.1: says WHY the trend is rebuilding, instead of the line silently
                    // shortening. Copy comes from the engine so it is testable without a view.
                    if let notice = StockSageVelocityHistory.preBasisNotice(velocityHistory.series) {
                        Text(notice).font(.system(size: mvFont8)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let ch = velocityHistory.change {
                        let movers = [ch.bestChangedTo.map { "best → \($0)" }, ch.fastestChangedTo.map { "fastest → \($0)" }].compactMap { $0 }
                        if !movers.isEmpty {
                            Text("Mover: \(movers.joined(separator: ", ")) — \(MoneyVelocityCopy.ownHistory)")
                                .font(.system(size: mvFont8)).foregroundStyle(DS.Palette.accentText).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let t = velocityHistory.trend {
                        let rising = t.direction == .rising, fading = t.direction == .fading
                        HStack(spacing: 5) {
                            Image(systemName: rising ? "arrow.up.right" : (fading ? "arrow.down.right" : "arrow.right"))
                                .font(.system(size: mvFont8, weight: .bold))
                                .foregroundStyle(rising ? DS.Palette.successSoft : (fading ? DS.Palette.warningSoft : .secondary))
                            Text(String(format: "Your opportunity set is %@ (recent gross wk-R %+.1f vs %+.1f early) — %@",
                                        t.direction.rawValue, t.recentAvg, t.earlyAvg, MoneyVelocityCopy.ownHistory))
                                .font(.system(size: mvFont8)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            // 5.1: plot only same-basis days. A 48x14pt sparkline cannot mark the
                            // boundary, so drawing pre- and post-fix days as one line would show a
                            // step no market made. The old rows stay on disk and are named by the
                            // notice below.
                            let plotted = StockSageVelocityHistory.comparable(velocityHistory.series)
                            if plotted.count >= 2 {
                                Sparkline(values: plotted.map(\.weeklyR))
                                    .stroke(rising ? DS.Palette.successSoft : (fading ? DS.Palette.warningSoft : DS.Palette.surfaceStroke),
                                            style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
                                    .frame(width: 48, height: 14)
                            }
                        }
                    }
                    if let ddPct = s.worstRunDrawdownPct, let losses = s.worstRunLosses {
                        Text(String(format: "⚠︎ Brake — your worst run (%d) at %.1g%%/trade ≈ −%.1f%% to the account. %@", losses, s.riskFraction * 100, ddPct * 100, MoneyVelocityCopy.drawdownBrake))
                            .font(.system(size: mvFont10, weight: .semibold))
                            .foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(String(format: "Risk warning: worst losing run %d trades at %.1g percent risk is about %.1f percent drawdown. Size to survive variance.", losses, s.riskFraction * 100, ddPct * 100))
                    } else if riskFrac == nil && hadBrakeContent {
                        Text("Enter risk % to see your drawdown brake.")
                            .font(.system(size: mvFont10, weight: .semibold))
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if let conc, let warning = StockSageExpectedValue.moneyVelocityConcentrationWarning(conc) {
                        Text(warning)
                            .font(.system(size: mvFont10, weight: .semibold))
                            .foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel("Velocity warning: the fastest \(conc.total) ideas are all \(conc.dominantClass) — concentration risk; size them as one bet")
                    }
                    Text(MoneyVelocityCopy.summary)
                        .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(DS.Palette.accent.opacity(0.3), lineWidth: 1))
            }
            .buttonStyle(LuxPressStyle())
            // Fold the risk warnings INTO the Button label — the override above collapses the Button to
            // one leaf, so the inner per-Text labels (drawdown brake, fast-lane concentration) are dead.
            .accessibilityLabel("Money velocity summary; tap for the best opportunity"
                // C1 wave: the Button override silences every child Text, which had dropped ALL
                // of today's headline facts for VoiceOver — speak them with the same net/gross
                // qualifiers the pixels carry.
                + ({ () -> String in
                    var t = ""
                    if let firstScanCaption { t += ". \(firstScanCaption)" }
                    if let sym = s.bestSymbol, let ev = s.bestEV { t += String(format: ". Best now %@, estimated EV %+.2f R gross", sym, ev) }
                    if let sym = s.fastestSymbol, let v = s.fastestVelocity { t += String(format: ". Fastest %@, %+.2f R per day net", sym, v) }
                    if let netWk = s.weeklyRNet {
                        t += String(format: ". Estimated %+.1f R per week net of estimated costs", netWk)
                        if let wk = s.weeklyRGrossSameBasket { t += String(format: ", gross %+.1f R before costs", wk) }
                        t += ", top \(s.weeklyTopCount ?? 3) — an estimate, not income"
                    } else if let wk = s.weeklyR {
                        t += String(format: ". Estimated %+.1f R per week gross, before costs — an estimate, not income", wk)
                    }
                    if !tomTiltDisclosureSuffix.isEmpty {
                        t += ". Best-now ranking includes a small seasonal month tilt."
                    }
                    if let acct = StockSageInput.positiveAmount(sizerAccount), let rp = StockSageInput.percent(sizerRiskPct),
                       StockSageExpectedValue.weeklyDollarsIncludesUnfundableRow(lane: velocityLane, account: acct, riskFraction: rp / 100, fxRatesToUSD: sizingFXRates(for: velocityLane.map(\.symbol))) {
                        t += ". Warning: at least one top setup cannot be sized (including missing FX) or is below the 1-share minimum; the dollar-per-week figure is not a placeable plan."
                    }
                    return t
                }())
                + ({ () -> String in
                    if let ddPct = s.worstRunDrawdownPct, let losses = s.worstRunLosses {
                        return String(format: ". Risk warning: worst losing run %d trades at %.1g percent risk is about %.1f percent drawdown.", losses, s.riskFraction * 100, ddPct * 100)
                    }
                    if riskFrac == nil && hadBrakeContent { return ". Enter risk percent to see your drawdown brake." }
                    return ""
                }())
                + ({ () -> String in
                    guard let conc, conc.isConcentrated else { return "" }
                    return ". Velocity warning: the fastest \(conc.total) ideas are all \(conc.dominantClass), concentration risk; size them as one bet."
                }()))
            .help(StockSageGlossary.moneyVelocityHelp)
            HStack(spacing: 6) {
                Spacer()
                Button {
                    var plan = "Research summary — not an order checklist. Refresh prices before any order.\n"
                        + StockSageExpectedValue.playbook(s)
                    if store.isSampleData {
                        // Parity with every sibling export: a sample-data playbook must carry the flag.
                        plan = "⚠ SAMPLE DATA — illustrative prices, NOT live quotes. Re-price before any order.\n" + plan
                    }
                                        PlatformClipboard.copy(plan)
                } label: {
                    Label("Copy research summary", systemImage: "doc.on.doc").font(.system(size: mvFont9, weight: .medium))
                }
                .buttonStyle(.plain).foregroundStyle(DS.Palette.accentText)
                .help("Copy a short, caveated money-velocity action list to the clipboard.")
            }
            }
        }
    }

    /// Always-visible best-move action CTA. Reuses the SAME `bestOpportunity` call
    /// `moneyVelocityCard`'s tap target already makes (no new fetch), `StockSagePositionSizer`
    /// for the size line, and `StockSageTodayPlan.build` for the copy action — identical to
    /// `bestOpportunityCard`, just rendered globally instead of only inside the Ideas tab.
    /// Renders nothing without a positive-EV buy idea (bestOpportunity's own `e.evR > 0`
    /// guard) — never manufactures a move. Crypto (`StockSageAllocation.assetClass == "Crypto"`,
    /// the SAME predicate `fastLaneStrip` already uses) gets the warning tint + an honest
    /// 24h-range variance line from the idea's ALREADY-STORED `realizedVol` — no new volatility
    /// computation.
    @ViewBuilder private var bestOpportunityCTA: some View {
        if let best = StockSageExpectedValue.bestOpportunity(store.ideas, regime: store.regime, earnings: store.earnings, liquidity: store.liquidity, seasonality: store.seasonality, calibration: store.convictionCalibration) {
            let idea = best.idea, ev = best.ev
            let isCrypto = StockSageAllocation.assetClass(idea.symbol) == "Crypto"
            let variance: Double? = isCrypto ? StockSageExpectedValue.dailyVariancePct(annualizedVol: idea.realizedVol) : nil
            // Round-H: same stale-price gap as bestOpportunityCard — this CTA renders the
            // identical sized/placeable order globally, not just on the Ideas tab.
            let staleAsOf = Self.staleAsOfPrice(idea.priceAsOf, now: displayDate)
            // D3 (rotation-3 triage): same two-axis upgrade as bestOpportunityCard — see the
            // comment there for the derivation (cardIsStale = analysisStale || priceStale;
            // staleAsOf non-nil exactly when priceStale).
            let cardIsStaleOverall = Self.cardIsStale(generatedAt: idea.generatedAt, now: displayDate, priceAsOf: idea.priceAsOf)
            let analysisStaleOnly = cardIsStaleOverall && staleAsOf == nil
            let snapshot = decisionSnapshot(for: idea)
            let ctaGate = snapshot.gate
            let ctaNetEV = snapshot.netEVR
            let todayFirstSymbol = StockSageTodayPlan.rankedActions(
                store.ideas, account: StockSageInput.positiveAmount(sizerAccount),
                riskFraction: StockSageInput.percent(sizerRiskPct).map { $0 / 100 },
                holds: velocityHolds, calibration: store.convictionCalibration, marketRegime: store.regime,
                earnings: store.earnings, liquidity: store.liquidity,
                positions: portfolio.positions, journalTrades: journal.trades,
                mode: .equityExecutableFirst, max: 1,
                fxRatesToUSD: sizingFXRates(for: store.ideas.map(\.symbol))).first?.symbol
            let crownDivergenceSuffix = (todayFirstSymbol != nil && todayFirstSymbol != idea.symbol)
                ? " Today's plan leads with \(todayFirstSymbol!) — different lens." : ""
            let sizeInfo: (text: String, isWarning: Bool, exceedsAccount: Bool) = {
                if let stop = idea.advice.stopPrice, let acct = StockSageInput.positiveAmount(sizerAccount),
                   let rp = StockSageInput.percent(sizerRiskPct),
                   let ps = sizedPosition(account: acct, riskFraction: rp / 100, symbol: idea.symbol, entry: idea.price, stop: stop) {
                    let pctUSD = pctOfAccountUSD(ps, symbol: idea.symbol, account: acct)
                    return (StockSagePositionSizer.summaryLine(ps, riskPct: rp, symbol: idea.symbol, pctOverride: pctUSD), pctUSD > 100 || ps.shares == 0, pctUSD > 100)
                }
                return ("Set account to size — add one in the position sizer below.", false, false)
            }()
            let accessibilityText: String = {
                var s = "Rules-based trade plan: \(idea.symbol), rules action \(idea.advice.action.rawValue), estimated EV \(String(format: "%.2f", ev.evR)) R gross, entry \(adaptivePrice(idea.price))"
                if let stop = idea.advice.stopPrice { s += ", stop \(adaptivePrice(stop))" }
                // C1 wave: the size line carries the loss-not-profit honesty tail and the
                // >100%-of-account warning tint — VoiceOver gets the same facts.
                s += ", " + sizeInfo.text
                if sizeInfo.exceedsAccount { s += ". Size warning: position exceeds account balance" }
                if let variance { s += String(format: ", typical 24-hour range plus or minus %.1f percent", variance) }
                if let staleAsOf {
                    s += ". Price as of \(staleAsOf.formatted(.relative(presentation: .named))) — not live; re-price before ordering"
                } else if analysisStaleOnly {
                    s += ". Analysis over 4h old — re-scan for a current read"
                }
                if let g = ctaGate {
                    s += ". Pre-trade gate: \(g.decision == .blocked ? "do not trade" : g.decision.rawValue)."
                }
                if let net = ctaNetEV {
                    s += String(format: ", about %+.2f R net estimated", net)
                }
                if !tomTiltDisclosureSuffix.isEmpty {
                    s += ". Ranking includes a small seasonal month tilt."
                }
                if !crownDivergenceSuffix.isEmpty {
                    if !s.hasSuffix(".") { s += "." }
                    s += crownDivergenceSuffix
                }
                if let firstScanCaption = Self.firstScanProgressCaption(isLoadingIdeas: store.isLoadingIdeas, ideasUpdated: store.ideasUpdated, progress: store.ideasProgress) {
                    if !s.hasSuffix(".") { s += "." }
                    s += " " + firstScanCaption
                }
                return s
            }()
            BestOpportunityActionCard(
                symbol: idea.symbol,
                actionLabel: "Rules: " + idea.advice.action.rawValue,
                actionColor: actionColor(idea.advice.action),
                actionTextColor: actionTextColor(idea.advice.action),
                isCrypto: isCrypto,
                entryText: "Entry ~\(adaptivePrice(idea.price))",
                stopText: idea.advice.stopPrice.map { "stop \(adaptivePrice($0))" },
                sizeText: sizeInfo.text + (ctaGate?.decision == .blocked ? " — gate: do NOT trade at this risk %" : ""),
                sizeIsWarning: sizeInfo.isWarning || ctaGate?.decision == .blocked,
                evText: String(format: "Est. EV %+.2fR (gross)", ev.evR)
                    + (ctaNetEV.map { String(format: " · ≈%+.2fR net est.", $0) } ?? ""),
                gateLabel: ctaGate.map { $0.decision == .blocked ? "DO NOT TRADE" : $0.decision.rawValue.uppercased() },
                gateColor: ctaGate.map { Self.gateChipColor($0.decision) } ?? .clear,
                caveatText: MoneyVelocityCopy.bestOpportunity + tomTiltDisclosureSuffix + crownDivergenceSuffix
                    + (Self.firstScanProgressCaption(isLoadingIdeas: store.isLoadingIdeas, ideasUpdated: store.ideasUpdated, progress: store.ideasProgress).map { " " + $0 } ?? ""),
                varianceText: variance.map { String(format: "Typical 24h range ±%.1f%% — size down for 24/7.", $0) },
                staleAsOfText: staleAsOf.map { "⚠︎ Price as of \($0.formatted(.relative(presentation: .named))) — not live; re-price before ordering." }
                    ?? (analysisStaleOnly ? "⚠︎ Analysis over 4h old — re-scan for a current read." : nil),
                accessibilityText: accessibilityText,
                onTap: { selectedIdea = idea },
                onCopy: {
                    // Use StockSageInput.positiveAmount/percent (comma-aware) to match the
                    // sizeInfo computation above and the bestOpportunityCard onCopy at line ~3304.
                    // Double("10,000") == nil; StockSageInput.positiveAmount("10,000") == 10000.
                    let plan = StockSageTodayPlan.build(
                        idea: idea, ev: ev,
                        account: StockSageInput.positiveAmount(sizerAccount),
                        riskFraction: StockSageInput.percent(sizerRiskPct).map { $0 / 100 },
                        daysToEarnings: store.earnings[idea.symbol.uppercased()]?.daysUntil,
                        isSample: store.isSampleData,
                        // TODAY-PARITY: same held-position awareness rankedActions/the ideas
                        // board's Held chip already carry — display-only.
                        positions: portfolio.positions,
                        // Round-H: flags a cache-stale price in the copied plan itself.
                        priceAsOf: idea.priceAsOf,
                        fxRatesToUSD: sizingFXRates(for: [idea.symbol]),
                        analysisStale: analysisStaleOnly, calibration: store.convictionCalibration)
                                        PlatformClipboard.copy(plan)
                },
                mvFont9: mvFont9,
                mvFont10: mvFont10,
                mvFont11: mvFont11,
                mvFont12: mvFont12,
                mvFont13: mvFont13,
                mvFont15: mvFont15)
        }
    }

    // Fast lane — the highest-turnover positive-EV setups, split into a crypto (24/7, ~3d hold)
    // board and an equity (9:30–4, ~12d hold) board, since blending them hides that the two run
    // on entirely different clocks (FASTMONEY_BACKLOG #7).
    /// The fast-lane strip's "$/week" sentence, built as a plain String OUTSIDE the ViewBuilder so
    /// its arithmetic + the same-basket-gross engine call don't tip `fastLaneStrip`'s body over the
    /// Swift type-check budget. Net-first (net when available, labeled gross beside); the gross
    /// parenthetical is the SAME-BASKET aware gross (F9 / engine's weeklyRGrossSameBasket path),
    /// never the unaware `wk` which can print gross below net across the 0.70 haircut; signs come
    /// from the values so a net-cost-demoted (negative) lane never renders "+$-42" (B1).
    private func fastLaneWeeklyDollarLine(wk: Double, netWkOpt: Double?, lane: [StockSageIdea],
                                          tradingDays: Double, acct: Double, rp: Double) -> String {
        let usd = (netWkOpt ?? wk) * acct * (rp / 100)
        let grossPart: String
        if netWkOpt != nil {
            let grossSame = StockSageExpectedValue.expectedWeeklyR(lane: lane, ideas: store.ideas, tradingDays: tradingDays, holds: velocityHolds, calibration: store.convictionCalibration, earnings: store.earnings, liquidity: store.liquidity) ?? wk
            let g = grossSame * acct * (rp / 100)
            grossPart = String(format: " (gross %@$%.0f)", g < 0 ? "-" : "+", abs(g))
        } else {
            grossPart = ""
        }
        return String(format: "≈ %@$%.0f/week at $%.0f account, %.1f%% risk — %@%@; estimate, high variance, NOT income.",
                      usd < 0 ? "-" : "+", abs(usd), acct, rp, netWkOpt != nil ? "net of est. costs" : "gross, before costs", grossPart)
    }

    @ViewBuilder private var fastLaneStrip: some View {
        let lane = StockSageExpectedValue.fastLane(store.ideas, holds: velocityHolds, calibration: store.convictionCalibration, earnings: store.earnings, liquidity: store.liquidity)
        if lane.count >= 2 {
            let split = (crypto: lane.filter { StockSageAllocation.assetClass($0.symbol) == "Crypto" },
                         equity: lane.filter { StockSageAllocation.assetClass($0.symbol) == "Equity" })
            // PERF-STRIP: computed once, reused below — was recomputed (each a full fastLane pass)
            // at every one of its 3 call sites in this view with byte-identical arguments.
            // BIND-ONCE (post-ship perf probe): now sourced from the `lane:` overload, which
            // takes the `lane` already bound above instead of re-deriving fastLane a 4th time.
            let tradingDays = StockSageExpectedValue.tradingDaysForLane(lane: lane)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "hare.fill").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.accentText)
                    Text("Fast lane — fastest compounding").font(.system(size: mvFont11, weight: .bold)).foregroundStyle(.white)
                    Spacer()
                    if !split.crypto.isEmpty {
                        DSSegmentPicker(cases: Array(FastLaneBoard.allCases),
                                        selection: $fastLaneBoard) { $0.rawValue }
                        #if os(macOS)
                        .frame(width: 200)
                        #else
                        .frame(maxWidth: 340)   // flexible on phone widths (375-440pt)
                        #endif
                        .accessibilityLabel("Fast-lane board filter")
                    }
                }
                // Why the order can differ from raw EV/day: it's ranked by growth RATE.
                Text("Ranked by growth rate (log-growth at ½-Kelly) — a steady compounder can out-rank a higher-EV/day but higher-variance lottery setup.")
                    .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

                if fastLaneBoard != .equities {
                    fastLaneBoardSection(title: "Crypto fast lane (base ~\(Int(cryptoHoldDays))d, 24/7)", ideas: split.crypto)
                }
                if fastLaneBoard != .crypto || split.crypto.isEmpty {
                    fastLaneBoardSection(title: "Equity swing lane (base ~\(Int(equityHoldDays))d)", ideas: split.equity)
                }

                if !split.crypto.isEmpty, !split.equity.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.left.and.right").font(.system(size: mvFont9)).foregroundStyle(.secondary)
                        if let c = store.laneCorrelationValue {
                            Text(String(format: "Correlation now: %.2f (%@)", c,
                                        c >= 0.5 ? "moving together — poor hedge" : (c <= -0.2 ? "genuinely offsetting" : "loosely related")))
                                .font(.system(size: mvFont9, weight: .medium))
                                .foregroundStyle(c >= 0.5 ? DS.Palette.warningSoft : DS.Palette.textSecondary)
                        } else if store.laneCorrelationCompleted {
                            // G1: attempt finished with no value (failed/policy-blocked) — say so
                            // instead of a "fetching…" spinner that would never resolve.
                            Text("Correlation unavailable").font(.system(size: mvFont9)).foregroundStyle(.secondary)
                        } else {
                            Text("Correlation — fetching…").font(.system(size: mvFont9)).foregroundStyle(.secondary)
                        }
                    }
                    .task(id: (split.crypto.map(\.symbol) + split.equity.map(\.symbol)).sorted()) {
                        guard !StockSageStore.isRunningTests else { return }
                        await store.refreshLaneCorrelation(holds: velocityHolds)
                    }
                    if StockSageExpectedValue.cryptoRotationDominant(crypto: split.crypto, equity: split.equity, holds: velocityHolds, calibration: store.convictionCalibration) {
                        Text("⚠︎ Fastest rotation is 24/7 crypto — gap risk; size down if you sleep. \(MoneyVelocityCopy.cannotHedgeOvernight)")
                            .font(.system(size: mvFont9, weight: .medium))
                            .foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let wk = StockSageExpectedValue.expectedWeeklyR(store.ideas, tradingDays: tradingDays, holds: velocityHolds, calibration: store.convictionCalibration) {
                    Text(String(format: "≈ %+.1fR/week gross, before costs, if you run the top %d — estimate, high variance, assumes you take and re-cycle these. Not a promise.", wk, Swift.min(3, lane.count)))
                        .font(.system(size: mvFont9, weight: .medium))
                        .foregroundStyle(DS.Palette.successSoft).fixedSize(horizontal: false, vertical: true)
                        .help(weeklyGrossHelp("Gross, before costs — sums the top fast-lane GROSS velocities. It can include ideas the net-cost floor demotes on the boards; the 'Fastest' pick excludes them. An estimate, not income.", tradingDays: tradingDays))
                    let netWkOpt = StockSageExpectedValue.netExpectedWeeklyR(lane: lane, ideas: store.ideas, tradingDays: tradingDays, holds: velocityHolds, calibration: store.convictionCalibration, earnings: store.earnings, liquidity: store.liquidity)
                    if let netWk = netWkOpt {
                        Text(String(format: "   ↳ %+.1fR/week net (after est. costs)", netWk))
                            .font(.system(size: fontCaveat)).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    // PERF-STRIP: expectedWeeklyDollars's body is exactly `wkR * account * riskFraction`
                    // once its guards pass — `wk` above IS that wkR (byte-identical args: same ideas,
                    // tradingDays, holds, calibration), so this avoids a second full fastLane recompute
                    // for arithmetic StockSageInput already guarded (acct/rp finite and positive).
                    if let acct = StockSageInput.positiveAmount(sizerAccount), let rp = StockSageInput.percent(sizerRiskPct) {
                        // C1/B1 arithmetic + the same-basket-gross engine call are hoisted into
                        // fastLaneWeeklyDollarLine (a plain func) so they don't tip fastLaneStrip's
                        // ViewBuilder body over the Swift type-check budget (it timed out inline).
                        Text(fastLaneWeeklyDollarLine(wk: wk, netWkOpt: netWkOpt, lane: lane, tradingDays: tradingDays, acct: acct, rp: rp))
                            .font(.system(size: mvFont9, weight: .medium))
                            .foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)   // neutral: estimate, not a realized gain
                            .help((netWkOpt != nil ? "Net of est. costs — weekly R × the dollar value of 1R. " : "Gross, before costs — weekly R × the dollar value of 1R. ") + "Can include ideas the net-cost floor demotes on the boards; the 'Fastest' pick excludes them. NOT income.")
                    }
                }
                if let conc = StockSageExpectedValue.fastLaneConcentration(lane: lane), conc.isConcentrated {
                    Text("⚠︎ Your top \(conc.total) fastest are all \(conc.dominantClass) — likely correlated; that's closer to ONE bet than \(conc.total). Size all \(conc.total) TOGETHER at 1-2% total risk, not per symbol.")
                        .font(.system(size: mvFont9, weight: .medium))
                        .foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                }
                explainer(MoneyVelocityCopy.fastLane)
                #if os(iOS)
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text("Hold est:").font(.system(size: mvFont9)).foregroundStyle(.secondary)
                    holdStepper(value: $cryptoHoldDays, range: 1...60, label: "crypto", unit: "d")
                    holdStepper(value: $equityHoldDays, range: 1...180, label: "equity", unit: "d")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .explain(Self.holdAnchorHelp)
                #else
                HStack(spacing: DS.Space.md) {
                    Text("Hold est:").font(.system(size: mvFont9)).foregroundStyle(.secondary)
                    Stepper(value: $cryptoHoldDays, in: 1...60, step: 1) {
                        Text("crypto \(Int(cryptoHoldDays))d").font(.system(size: mvFont9)).foregroundStyle(.white)
                    }.frame(maxWidth: 132)
                    Stepper(value: $equityHoldDays, in: 1...180, step: 1) {
                        Text("equity \(Int(equityHoldDays))d").font(.system(size: mvFont9)).foregroundStyle(.white)
                    }.frame(maxWidth: 132)
                    Spacer(minLength: 0)
                }
                .explain(Self.holdAnchorHelp)
                #endif
            }
            .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Palette.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(DS.Palette.accent.opacity(0.25), lineWidth: 1))
            .help(StockSageGlossary.explain(.fastLane))
        }
    }

    /// One asset-class sub-board (title + up to 5 rows). Hidden entirely when its bucket is empty
    /// (e.g. an all-equity day shows no "Crypto fast lane" header at all).
    @ViewBuilder private func fastLaneBoardSection(title: String, ideas: [StockSageIdea]) -> some View {
        if !ideas.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title.uppercased()).font(.system(size: mvFont8, weight: .semibold)).foregroundStyle(.secondary)
                ForEach(ideas.prefix(5), id: \.id) { idea in fastLaneRow(idea) }
            }
        }
    }

    /// A single fast-lane row — factored out of the old inline ForEach so both boards share it
    /// byte-identically (same fields, same accessibility label as before the split).
    @ViewBuilder private func fastLaneRow(_ idea: StockSageIdea) -> some View {
        if let v = StockSageExpectedValue.velocity(for: idea, holds: velocityHolds, calibration: store.convictionCalibration) {
            let floorFlag = StockSageExpectedValue.netCostFloorFlag(for: idea, holds: velocityHolds, calibration: store.convictionCalibration)
            let earnFlag  = StockSageExpectedValue.earningsRankFlag(for: idea, earnings: store.earnings)
            Button { selectedIdea = idea } label: {
                HStack(spacing: DS.Space.sm) {
                    Text(idea.symbol).font(.system(size: mvFont12, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 84, alignment: .leading)
                    Text(String(format: "%+.3fR/day gross", v)).font(.system(size: mvFont11, design: .monospaced))
                        .foregroundStyle(DS.Palette.successSoft)
                    // Momentum dot FIRST (highest-differential signal), then
                    // earnings and floor badges. "24/7 · volatile" removed —
                    // the section header already says "24/7" for all crypto rows.
                    // FASTMONEY #5 — momentum quality dot: colored indicator when the field is
                    // non-nil (nil → show NOTHING, per honesty-floor: no fabricated neutral).
                    // Natural values are 0, 1/3, 2/3, 1 (3 binary signals averaged).
                    if let mq = idea.momentumQuality {
                        let mqHot   = mq >= 2.0 / 3.0
                        let mqMixed = mq >= 1.0 / 3.0
                        let mqColor = mqHot ? DS.Palette.successSoft : mqMixed ? DS.Palette.warningSoft : DS.Palette.dangerSoft
                        let mqLabel = mqHot ? "hot" : mqMixed ? "mixed" : "cold"
                        HStack(spacing: 3) {
                            Circle().fill(mqColor).frame(width: 5, height: 5)
                            Text(mqLabel).font(.system(size: mvFont8)).foregroundStyle(mqColor)
                        }
                        .help("Momentum read: ER trend + MACD histogram + 21-day return — short histories may use fewer than 3 signals. A 1-day blip is not a 3-12d win. Descriptive, not predictive.")
                    }
                    if !earnFlag.badge.isEmpty {
                        Text(earnFlag.badge).font(.system(size: mvFont8))
                            .foregroundStyle(earnFlag.isDemoted ? DS.Palette.warningSoft : .secondary)
                    }
                    if floorFlag.isDeranked {
                        Text("below net-cost floor").font(.system(size: mvFont8)).foregroundStyle(DS.Palette.warningSoft)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: mvFont8)).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(LuxPressStyle())
            .accessibilityLabel({
                var label = "\(idea.symbol): \(String(format: "%+.3f", v)) R per day gross velocity"
                // a11y: momentum first (matches new visual order), 24/7 retained for VoiceOver users
                if let mq = idea.momentumQuality {
                    let mqLabel = mq >= 2.0/3.0 ? "hot" : mq >= 1.0/3.0 ? "mixed" : "cold"
                    label += ", momentum \(mqLabel)"
                }
                if StockSageAllocation.assetClass(idea.symbol) == "Crypto" { label += ", 24/7 volatile" }
                if !earnFlag.badge.isEmpty { label += ", \(earnFlag.badge)" }
                if floorFlag.isDeranked { label += ", below net-cost floor" }
                label += ". Tap for the plan."
                return label
            }())
        }
    }

    // Today's ranked action list (FASTMONEY_BACKLOG #4) — the fast lane's top-3 by velocity,
    // each row already sized (PositionSizer, the account/risk% set below) and gated
    // (TradeGate) so "do I take #1 or #2 today?" doesn't require opening 3 detail sheets.
    // Same fast-lane ordering as fastLaneStrip above; this adds the size + verdict it doesn't show.
    @ViewBuilder private var todaysActionsCard: some View {
        let plans = StockSageTodayPlan.rankedActions(
            store.ideas,
            account: StockSageInput.positiveAmount(sizerAccount),
            riskFraction: StockSageInput.percent(sizerRiskPct).map { $0 / 100 },
            holds: velocityHolds,
            calibration: store.convictionCalibration,
            marketRegime: store.regime,
            earnings: store.earnings,
            liquidity: store.liquidity,
            // TODAY-PARITY: same held/journal awareness the ideas board's Held/Traded chips
            // already carry — display-only (see TodayActionPlan.heldShares doc).
            positions: portfolio.positions,
            journalTrades: journal.trades,
            mode: .equityExecutableFirst,
            fxRatesToUSD: sizingFXRates(for: store.ideas.map(\.symbol)))
        let globalBestSymbol = StockSageExpectedValue.bestOpportunity(store.ideas, regime: store.regime, earnings: store.earnings, liquidity: store.liquidity, seasonality: store.seasonality, calibration: store.convictionCalibration)?.idea.symbol
        MarketsTodayActionsCard(plans: plans, isSampleData: store.isSampleData,
                                loadedFromCache: store.loadedFromCache, onSelectSymbol: { symbol in
            if let idea = store.ideas.first(where: { $0.symbol == symbol }) { selectedIdea = idea }
        }, globalBestSymbol: globalBestSymbol,
        onLogFill: { symbol in
            guard let idea = store.ideas.first(where: { $0.symbol == symbol }) else { return }
            if isLoggableIdea(idea.advice.action) { prefillTradeFromIdea(idea) } else { selectedIdea = idea }
        }, paperStore: paperStore)
    }

    // Strategy backtest — the advisor's rules aggregated across the sample universe.
    private var strategyBacktestPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "chart.bar.xaxis").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Strategy backtest").font(.system(size: fontCardTitle, weight: .semibold)).foregroundStyle(.white)
                        .help(StockSageGlossary.strategyHelp)
                    // Two different kinds of sentence share this slot, so they get different
                    // treatment. WITH a result it reports what was actually tested ("Tested
                    // 22/24 names") — a measurement, stays visible. WITHOUT one it is purely a
                    // description of what the backtest would do, so it collapses like any other
                    // teaching text.
                    if let bt = store.strategyBacktest {
                        Text("Tested \(bt.symbolsTested)/\(StockSageStrategyBacktest.sampleSymbols.count) names, ~5 years — does the system hold up?")
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else {
                        explainer("The advisor's rules across the sample (~\(StockSageStrategyBacktest.sampleSymbols.count) names), ~5 years — does the system hold up?")
                    }
                }
                Spacer()
                Button { Task { await store.refreshStrategyBacktest() } } label: {
                    HStack(spacing: 6) {
                        Group {
                            if store.isLoadingStrategy { ProgressView().controlSize(.small).tint(.white) }
                            else { Image(systemName: "play.fill").font(.system(size: mvFont10, weight: .semibold)) }
                        }
                        Text(store.isLoadingStrategy ? "Running…" : "Run").font(.system(size: mvFont11, weight: .semibold)).contentTransition(.opacity)
                    }
                    .foregroundStyle(.white).padding(.horizontal, 11).padding(.vertical, 6)
                    .background(DS.Palette.accent, in: Capsule())
                }
                .buttonStyle(LuxPressStyle()).disabled(store.isLoadingStrategy)
                .help("Backtest the advisor's rules across the sample universe (~5y each)")
            }
            if let e = store.strategyError {
                Text(e).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
            }
            if let s = store.strategyBacktest {
                LazyVGrid(columns: financialMetricColumns, alignment: .leading, spacing: DS.Space.md) {
                    strategyBacktestMetrics(s)
                }
                if !s.isSignificant && s.totalTrades > 0 {
                    Text("⚠︎ \(s.totalTrades) trades — still a small sample; treat as illustrative.")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                }
                // Honest significance vs the t>3 multiple-testing bar (matches the per-symbol panel).
                // PASS requires enough trades AND the fat-tail-corrected t too — never a green check
                // next to a "not meaningful yet" verdict or on a normal-assumption t the tails sink.
                if s.totalTrades > 0 {
                    let pass = s.passesHonestSignificance
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                        Image(systemName: pass ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: mvFont10))
                        Text(s.significanceVerdict).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption2)
                    .foregroundStyle(pass ? DS.Palette.successSoft : DS.Palette.warningSoft)
                    .help("Harvey-Liu-Zhu (2016): with many strategy variants tried, the significance bar rises to t>3 (not 2.0). Necessary, not sufficient.")
                }
                // Deflated Sharpe: the honest "real edge" bar — PSR plus selection-bias haircut for
                // ~estimatedStrategyTrials variants tried. DSR > 0.95 is the engine's own definition
                // of "real edge" (StockSageDeflatedSharpe.Result.passes). The per-symbol panel shows
                // PSR only (no selection-bias term); this panel shows both so the two read together.
                if s.totalTrades > 0, let d = s.deflatedSharpe {
                    // #8 (mirrors round-g FIX-4 for the per-symbol PSR): the green DSR seal must not
                    // sit beside this panel's own "<100 trades, not meaningful yet" verdict. DSR
                    // populates at n≥4 and a high small-sample Sharpe can clear 0.95, so gate the
                    // glyph/word/color on isSignificant too (deflatedSharpeShowsPass). The DSR NUMBER
                    // still always shows — only the PASS seal/word is withheld until the sample is
                    // statistically meaningful.
                    let dpass = s.deflatedSharpeShowsPass
                    let dWord = s.isSignificant ? (dpass ? "PASS (honest bar >95%)" : "UNPROVEN (honest bar >95%)")
                                                : "UNPROVEN (sample too small — <100 trades)"
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                        Image(systemName: dpass ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: mvFont10))
                        Text(String(format: "Deflated Sharpe (selection-bias haircut, ~%d variants tried): DSR %.0f%% — %@.",
                                    d.trials, d.dsr * 100, dWord))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption2)
                    .foregroundStyle(dpass ? DS.Palette.successSoft : DS.Palette.warningSoft)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(String(format: "Deflated Sharpe, selection bias haircut for %d variants. DSR %.0f percent. %@.",
                                               d.trials, d.dsr * 100,
                                               dpass ? "Passes the honest bar"
                                                     : (s.isSignificant ? "Unproven, below honest bar"
                                                                        : "Unproven, sample too small under 100 trades")))
                    .help(StockSageDeflatedSharpe.caveat)
                }
                Text(s.caveat).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let cal = store.convictionCalibration {
                let assumed = cal.method == .identity
                HStack(spacing: 6) {
                    Image(systemName: assumed ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                        .font(.system(size: mvFont11))
                        .foregroundStyle(assumed ? DS.Palette.warningSoft : DS.Palette.successSoft)
                    Text(assumed
                         ? "EV win-prob is currently the identity floor — conviction, capped at the conservative ~\(StockSageExpectedValue.assumedWinBandLabel) prior when the sample is too thin to validate out-of-sample, used as win%, assumed, not measured; more closed trades let a real fit earn 'measured'."
                         : (cal.method == .platt
                            ? "EV fitted from \(cal.sampleSize) realized trades (your journal when rich enough, else the backtest) — a central fit, not a conservative bound."
                            : "EV calibrated from \(cal.sampleSize) realized trades (your journal when rich enough, else the backtest) — measured, not assumed."))
                        .font(.caption2)
                        .foregroundStyle(assumed ? DS.Palette.warningSoft : DS.Palette.successSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .help(cal.chipHelp)
            }
            // Out-of-sample honesty check: does the conviction map hold on trades it was NOT fit on?
            if let oos = store.calibrationOOS {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: oos.addsSkill ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: mvFont11))
                        .foregroundStyle(oos.addsSkill ? DS.Palette.successSoft : DS.Palette.warningSoft)
                    Text(oos.addsSkill
                         ? String(format: "Conviction map holds out-of-sample: Brier %.2f vs %.2f no-skill baseline (%d test trades) — small sample, still firming up.", oos.oosBrier, oos.baselineBrier, oos.n)
                         : String(format: "Out-of-sample check: not beating the base-rate yet (Brier %.2f vs %.2f, %d test trades) — small sample, treat as unproven.", oos.oosBrier, oos.baselineBrier, oos.n))
                        .font(.caption2)
                        .foregroundStyle(oos.addsSkill ? DS.Palette.successSoft : DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .help("Fits the conviction→win-probability map on your earlier trades and scores it on later, held-out ones (purged/embargoed split). It earns trust only by beating a no-skill base-rate predictor out-of-sample. Noisy on a small journal.")
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .fill(DS.Bezel.cardFill)
                .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    @ViewBuilder
    private func strategyBacktestMetrics(_ s: StrategyBacktest) -> some View {
        ideaMetric("Trades", "\(s.totalTrades)")
        ideaMetric("Win", String(format: "%.0f%%", s.blendedWinRate * 100),
                   color: BacktestVerdict.metricColor(positive: s.blendedWinRate >= 1.0 / 3, significant: s.isSignificant))
        ideaMetric("Avg R", String(format: "%+.2f", s.avgR),
                   color: BacktestVerdict.metricColor(positive: s.avgR >= 0, significant: s.isSignificant))
        ideaMetric("Total R", String(format: "%+.0f", s.totalR),
                   color: BacktestVerdict.metricColor(positive: s.totalR >= 0, significant: s.isSignificant))
        ideaMetric("Worst-name DD", String(format: "−%.0fR", s.worstDrawdownR), color: DS.Palette.dangerSoft)
        ideaMetric("Pooled DD (eq-wt)", String(format: "−%.0fR", s.pooledDrawdownR), color: DS.Palette.dangerSoft)
            .help("Equal-weight pooled proxy: all trades across all names, sorted chronologically, cumulative-R worst peak-to-trough. Ignores position sizing and concurrency — not a true sized-portfolio drawdown. Typically larger than worst single-name DD because losses across symbols stack in time.")
        ideaMetric("Profit.", "\(s.symbolsProfitable)/\(s.symbolsWithTrades)")
    }

    // Backtest result panel — appears when a symbol has been (or is being) tested.
    @ViewBuilder private var backtestPanel: some View {
        if store.isBacktesting || store.backtest != nil || store.backtestError != nil {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack(spacing: DS.Space.sm) {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: mvFont13)).foregroundStyle(DS.Palette.accentText)
                    Text(backtestTitle).font(.system(size: mvFont13, weight: .semibold)).foregroundStyle(.white)
                    Spacer()
                    if store.isBacktesting { ProgressView().controlSize(.small).tint(DS.Palette.accent) }
                }
                if let err = store.backtestError {
                    Text(err).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                } else if let bt = store.backtest {
                    LazyVGrid(columns: financialMetricColumns, alignment: .leading, spacing: DS.Space.md) {
                        ideaMetric("Trades", "\(bt.trades)")
                        ideaMetric("Win", String(format: "%.0f%%", bt.winRate * 100),
                                   color: BacktestVerdict.metricColor(positive: bt.winRate >= 1.0 / 3, significant: bt.isSignificant))
                        ideaMetric("Avg R", String(format: "%+.2f", bt.avgR),
                                   color: BacktestVerdict.metricColor(positive: bt.avgR >= 0, significant: bt.isSignificant))
                        ideaMetric("Total R", String(format: "%+.1f", bt.totalR),
                                   color: BacktestVerdict.metricColor(positive: bt.totalR >= 0, significant: bt.isSignificant))
                        ideaMetric("Max DD", String(format: "−%.1fR", bt.maxDrawdownR), color: DS.Palette.dangerSoft)
                        // bt.sharpe is 0 when <2 trades or zero variance (engine sentinel, not a measurement).
                        ideaMetric("Sharpe", bt.trades >= 2 ? String(format: "%.2f", bt.sharpe) : "n/a")
                    }
                    if !bt.isSignificant && bt.trades > 0 {
                        Text("⚠︎ Only \(bt.trades) trades — too small a sample to trust; treat as illustrative.")
                            .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                    } else if bt.trades == 0 {
                        Text("The rules never triggered a long entry over this window.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    if bt.openAtEndCount > 0 {
                        Text("⚠︎ \(bt.trades - bt.openAtEndCount) closed · \(bt.openAtEndCount) open at end — open trades exit at last close, so avgR may be optimistic.")
                            .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                    }
                    // Real-edge confidence: PSR (sample/skew/fat-tail haircut) + out-of-sample decay (overfit).
                    if let psr = bt.probabilisticSharpe {
                        let pass = psr > 0.95 && bt.isSignificant
                        let verdictWord = bt.isSignificant ? (pass ? "PASS" : "BELOW BAR") : "BELOW BAR (sample too small)"
                        HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                            Image(systemName: pass ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                                .font(.system(size: mvFont10))
                            Text(String(format: "Real-edge confidence (PSR): %.0f%% — %@ (P(true Sharpe > 0) after a sample/skew/fat-tail haircut; clears sample/skew bar but does NOT include the multi-name selection-bias haircut — see strategy backtest for DSR).", psr * 100, verdictWord))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.caption2)
                        .foregroundStyle(pass ? DS.Palette.successSoft : DS.Palette.warningSoft)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(String(format: "Real edge confidence, probabilistic Sharpe ratio %.0f percent, %@.", psr * 100, verdictWord))
                        .accessibilityHint(StockSageDeflatedSharpe.caveat)
                        .help(StockSageDeflatedSharpe.caveat)
                    }
                    // Significance vs the t>3 multiple-testing bar (Harvey-Liu-Zhu 2016): t>2 is NOT
                    // enough once you've tried many rule variants. Necessary, not sufficient.
                    if bt.isSignificant {
                        let pass = bt.clearsMultipleTestingBar
                        HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                            Image(systemName: pass ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                                .font(.system(size: mvFont10))
                            Text(bt.significanceVerdict).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.caption2)
                        .foregroundStyle(pass ? DS.Palette.successSoft : DS.Palette.warningSoft)
                        .help("Harvey-Liu-Zhu (2016): once many strategy variants are tried, the significance bar rises to t>3 (not the textbook 2.0). This is necessary, not sufficient — it can't see how many variants you actually tested.")
                    }
                    if let d = bt.decay {
                        // decayRatio is 0 when isAvgR ≤ 0 (engine sentinel: no in-sample edge to decay
                        // from). Saying "kept 0% of the edge" in that case is nonsense — show the
                        // raw transition instead so the user sees what actually happened.
                        let tail = d.isRedFlag ? " — RED FLAG: likely overfit; the edge collapsed out-of-sample."
                                               : (d.oosSignificant ? "." : " — OOS sample thin (<20), low confidence.")
                        HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                            if d.isRedFlag {
                                Image(systemName: "exclamationmark.octagon.fill").font(.system(size: mvFont10))
                            }
                            if d.isAvgR <= 0 {
                                Text(String(format: "No in-sample edge to decay from (in-sample %+.2fR → out-of-sample %+.2fR)%@",
                                            d.isAvgR, d.oosAvgR, tail))
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                Text(String(format: "Out-of-sample: kept %.0f%% of the edge (in-sample %+.2fR → out-of-sample %+.2fR)%@",
                                            d.decayRatio * 100, d.isAvgR, d.oosAvgR, tail))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(d.isRedFlag ? DS.Palette.dangerSoft : .secondary)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(d.isAvgR <= 0
                            ? String(format: "No in-sample edge. In sample %+.2f R, out of sample %+.2f R.%@",
                                     d.isAvgR, d.oosAvgR, tail)
                            : String(format: "Out of sample, kept %.0f percent of the edge. In sample %+.2f R to out of sample %+.2f R.%@",
                                     d.decayRatio * 100, d.isAvgR, d.oosAvgR, tail))
                    }
                    if let trail = store.backtestTrail, bt.trades > 0, trail.trades > 0 {
                        let ddBetter = trail.maxDrawdownR < bt.maxDrawdownR - 0.05
                        let retBetter = trail.avgR > bt.avgR + 0.005
                        // A tie is a tie — don't declare a winner when neither margin is cleared.
                        let ddWorse = bt.maxDrawdownR < trail.maxDrawdownR - 0.05
                        let retWorse = bt.avgR > trail.avgR + 0.005
                        let verdict = ddBetter
                            ? (retBetter ? "trail wins on both" : "trail cuts drawdown, gives up some return")
                            : (retBetter ? "trail adds return at a deeper drawdown"
                               : (!ddWorse && !retWorse ? "about a wash here" : "fixed 2:1 holds up better here"))
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                                Image(systemName: "arrow.triangle.branch").font(.system(size: mvFont10))
                                Text(String(format: "Left-tail truncation (fixed 2:1 → trail): worst trade %+.2fR → %+.2fR · worst drawdown −%.1fR → −%.1fR · per-trade stdev %.2f → %.2f (realized, net of round-trip costs, this symbol's 5y).",
                                            bt.worstTradeR, trail.worstTradeR, bt.maxDrawdownR, trail.maxDrawdownR, bt.stdevR, trail.stdevR))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Text(String(format: "Return effect: avg %+.2fR → %+.2fR — %@ — a momentum/regime bet that can be negative, not a free improvement.",
                                        bt.avgR, trail.avgR, verdict))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.caption2).foregroundStyle(.secondary)
                        .help("Same entry rules, two exits, both charged the round-trip cost. Under a random walk a stop always LOWERS expected return (Kaminski-Lo) — any avg-R gain is a regime bet. The robust, mechanical part is the vol/tail cut (Han-Zhou-Zhu: left-tail truncation) — a risk-preference trade, not alpha. One symbol's 5y, whole-window (not per-regime); trade counts differ between modes. RESEARCH_2026-06-27_quant_engine_II.md checklist #3.")
                    }
                    if let u = store.underwater, !u.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Buy & hold underwater (5y)").font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)
                                Spacer()
                                Text(String(format: "worst −%.0f%% · longest %d bars under", u.maxDrawdown, u.longestUnderwaterBars))
                                    .font(.system(size: mvFont9, weight: .semibold)).foregroundStyle(DS.Palette.dangerSoft)
                            }
                            underwaterSparkline(u)
                        }
                    }
                    Text("Past performance ≠ future. Survivorship bias — only currently-listed names are tested. Rules are fixed, not optimized per symbol.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(DS.Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Palette.accent.opacity(0.07),
                        in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .stroke(DS.Palette.accent.opacity(0.30), lineWidth: 1))
            .transition(.opacity.combined(with: .offset(y: -4)))
        }
    }

    /// Red area chart hanging from a 0 (new-high) line down to the worst drawdown.
    private func underwaterSparkline(_ u: UnderwaterCurve) -> some View {
        // Downsample for the path (5y daily ≈ 1250 pts) while keeping depth/duration from the full series.
        let s = u.series
        // Min-preserving buckets: each plotted point is the WORST (most negative)
        // value in its window, so downsampling can never skip the trough and
        // visually understate the drawdown vs the stated worst number.
        let k = max(1, s.count / 240)
        let plot: [Double] = s.count > 240
            ? stride(from: 0, to: s.count, by: k).map { lo in s[lo..<min(lo + k, s.count)].min() ?? s[lo] }
            : s
        let denom = -Swift.max(u.maxDrawdown, 0.5)   // bottom of the chart (avoid /0)
        return GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let n = plot.count
            let point: (Int) -> CGPoint = { i in
                let x = n > 1 ? w * CGFloat(i) / CGFloat(n - 1) : 0
                let frac = CGFloat(plot[i] / denom)   // 0 at a new high → 1 at the worst
                return CGPoint(x: x, y: h * min(max(frac, 0), 1))
            }
            ZStack {
                Path { p in
                    guard n > 0 else { return }
                    p.move(to: CGPoint(x: 0, y: 0))
                    for i in 0..<n { p.addLine(to: point(i)) }
                    p.addLine(to: CGPoint(x: w, y: 0))
                    p.closeSubpath()
                }.fill(DS.Palette.danger.opacity(0.18))
                Path { p in
                    guard n > 0 else { return }
                    p.move(to: point(0))
                    for i in 1..<n { p.addLine(to: point(i)) }
                }.stroke(DS.Palette.danger.opacity(0.85), lineWidth: 1)
            }
        }
        .frame(height: 34)
        .accessibilityLabel(String(format: "Underwater curve, worst drawdown %.0f percent", u.maxDrawdown))
    }

    /// UI-wave (Gemini #3, detail sheet): compact waterfall of the per-idea sizing-brake
    /// chain — base half-Kelly → regime-adjusted → vol-regime-brake. ONLY numbers that
    /// already exist per-idea and are already shown/derivable on this sheet (Base size /
    /// Regime size / Vol-adj, same symbols as the HStack above) — no fabricated stages.
    /// Correlation de-weighting + heat cap are PORTFOLIO-level (allocator), so they get no
    /// per-idea bar; the footer reuses the exact established `sizeMetricHelp` wording.
    /// A stage whose input is nil is omitted entirely (nil ⇒ nothing rendered); fewer than
    /// 2 resolved stages ⇒ the whole waterfall renders nothing (no single-bar waterfall).
    private func sizingBrakeStages(_ idea: StockSageIdea) -> [(label: String, value: Double)] {
        let a = idea.advice
        guard a.suggestedWeight > 0 else { return [] }
        var stages: [(label: String, value: Double)] = [("Base size", a.suggestedWeight)]
        if let r = store.regime {
            let adj = StockSageRegime.adjustedWeight(base: a.suggestedWeight, bias: r.sizingBias, cap: StockSageAdvisor.maxWeight)
            stages.append(("Regime size", adj))
        }
        if let vr = idea.volRegime {
            stages.append(("Vol-adj size", a.suggestedWeight * vr.sizingMultiplier))
        }
        return stages
    }

    @ViewBuilder private func sizingBrakeWaterfall(_ idea: StockSageIdea) -> some View {
        let stages = sizingBrakeStages(idea)
        if stages.count >= 2 {
            let base = stages[0].value
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sizing brakes").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(stages.indices, id: \.self) { i in
                        let s = stages[i]
                        HStack(spacing: 8) {
                            Text(s.label).font(.system(size: mvFont9)).foregroundStyle(.secondary)
                                .frame(width: 78, alignment: .leading)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.08)).frame(height: 8)
                                    Capsule().fill(i == 0 ? DS.Palette.accent : DS.Palette.textSecondary)
                                        .frame(width: max(4, geo.size.width * min(max(base > 0 ? s.value / base : 0, 0), 1)), height: 8)
                                }
                            }
                            .frame(height: 8)
                            Text(String(format: "%.1f%%", s.value * 100))
                                .font(.system(size: mvFont9, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white).frame(width: 42, alignment: .trailing)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(s.label) \(String(format: "%.1f", s.value * 100)) percent")
                    }
                    explainer("Correlation de-weighting and the heat cap apply at the portfolio level, not shown per-idea. Each brake is shown applied to Base independently — they compound in the Deploy plan. " + Self.sizeMetricHelp)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DS.Palette.surfaceAlt))
        }
    }

    @ViewBuilder private var positionSizerHeaderIcon: some View {
        Image(systemName: "function").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.accentText)
        Text("Position size").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var positionSizerAcctRiskFields: some View {
        journalField("10000", text: $sizerAccount, width: 72, title: "Account (USD)")
            .accessibilityLabel("Account size in dollars")
        journalField("1", text: $sizerRiskPct, width: 40, title: "Risk (%)")
            .accessibilityLabel("Risk percent per trade")
    }

    @ViewBuilder private func positionSizerPanel(_ idea: StockSageIdea) -> some View {
        if let stop = idea.advice.stopPrice {
            let entry = idea.price
            VStack(alignment: .leading, spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        positionSizerHeaderIcon
                        Spacer()
                        positionSizerAcctRiskFields
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) { positionSizerHeaderIcon; Spacer() }
                        HStack(spacing: 6) { positionSizerAcctRiskFields }
                    }
                }
                if let acct = parsedAccount, let rf = parsedRiskFraction,
                   let ps = sizedPosition(account: acct, riskFraction: rf, symbol: idea.symbol, entry: entry, stop: stop),
                   let usdFactor = StockSagePositionSizer.rawQuoteUnitToUSD(symbol: idea.symbol,
                                                                           fxRatesToUSD: sizingFXRates(for: [idea.symbol])) {
                    let notionalUSD = ps.notional * usdFactor
                    let atRiskUSD = ps.dollarsAtRisk * usdFactor
                    let pctOfAccountUSD = notionalUSD / acct * 100
                    let leveraged = pctOfAccountUSD > 100
                    if ps.shares >= 1 {
                        HStack(spacing: DS.Space.sm) {
                            ideaMetric("Shares", "\(ps.shares)", color: DS.Palette.accentText)
                            ideaMetric("At risk", StockSageCurrency.approxAmount(ps.dollarsAtRisk, symbol: idea.symbol), color: DS.Palette.dangerSoft)
                            ideaMetric("Notional", StockSageCurrency.approxAmount(ps.notional, symbol: idea.symbol))
                            ideaMetric("% acct", String(format: "%.0f%%", pctOfAccountUSD),
                                       color: leveraged ? DS.Palette.dangerSoft : .white)
                            Spacer(minLength: 0)
                        }
                        // % of account from the FLOORED dollars-at-risk (was the requested risk %, which
                        // overstates the loss it sits beside once shares round down). USD-converted so a
                        // non-USD holding's loss reads against the USD account correctly.
                        Text("Sizes the LOSS: a stop-out at \(adaptivePrice(stop)) costs ~$\(String(format: "%.0f", atRiskUSD)) (\(String(format: "%.2f", atRiskUSD / acct * 100))% of the account). Not a profit promise.")
                            .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Below the 1-share minimum at your account size — raise the account or risk %, or tighten the stop. This is NOT a zero-risk trade.")
                            .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    }
                    // One side derivation for BOTH risk lines below — a sell/reduce idea is a genuine
                    // short-side plan (stop above entry), and both the leverage liquidation price and
                    // the gap scenario are side-dependent.
                    let isShortIdea = idea.advice.action == .sell || idea.advice.action == .reduce
                    if leveraged, let lev = StockSageLeverage.assess(account: acct, notional: notionalUSD, entry: entry,
                                                                     isShort: isShortIdea) {
                        Text("⚠︎ " + lev.verdict)
                            .font(.system(size: mvFont9))
                            .foregroundStyle(lev.canLoseMoreThanAccount ? DS.Palette.dangerSoft : DS.Palette.warningSoft)
                            .fixedSize(horizontal: false, vertical: true)
                            .help(StockSageLeverage.caveat)
                            .accessibilityLabel("Leverage warning. " + lev.verdict)
                    }
                    let gapSide: TradeSide = isShortIdea ? .short : .long
                    let acctNative = acct / usdFactor
                    if let gap = StockSageGapRisk.scenario(side: gapSide, entry: entry, stop: stop,
                                                           shares: Double(ps.shares), gapPct: 0.20, accountEquity: acctNative) {
                        // BUGHUNT_NEWENGINES #2 residual: the row keeps the single 20% headline;
                        // the hover tooltip now carries the FULL what-if ladder (weekend 5% /
                        // earnings 8% / crypto-flash 20% / halt-reopen 35%) — the "a stop is not
                        // a fill" table, without adding card height. Illustrative magnitudes,
                        // never probabilities (the caveat leads the tooltip and says so).
                        let ladder = StockSageGapRisk.worstCase(side: gapSide, entry: entry, stop: stop,
                                                                shares: Double(ps.shares), accountEquity: acctNative)
                            .map { "• " + $0.verdict }.joined(separator: "\n")
                        Text("⚠︎ " + gap.verdict)
                            .font(.system(size: mvFont9))
                            .foregroundStyle(gap.exceedsAccount ? DS.Palette.dangerSoft : DS.Palette.warningSoft)
                            .fixedSize(horizontal: false, vertical: true)
                            .help(ladder.isEmpty ? StockSageGapRisk.caveat : StockSageGapRisk.caveat + "\n\n" + ladder)
                            .accessibilityLabel("Gap risk warning. " + gap.verdict)
                    }
                } else if StockSagePositionSizer.rawQuoteUnitToUSD(symbol: idea.symbol, fxRatesToUSD: sizingFXRates(for: [idea.symbol])) == nil {
                    Text(StockSagePositionSizer.unavailableFXMessage)
                        .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Enter a valid account size and risk %.").font(.system(size: mvFont9)).foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DS.Palette.surfaceAlt))
        }
    }

    private struct IdeaChipChrome: ViewModifier {
        let tint: Color
        func body(content: Content) -> some View {
            content
                .padding(.horizontal, IdeaSpace.chipH).padding(.vertical, IdeaSpace.chipV)
                .background(tint.opacity(0.14), in: Capsule())
                .overlay(Capsule().stroke(tint.opacity(0.35), lineWidth: 0.5))
        }
    }

    private func riskChip(_ flag: RiskFlag) -> some View {
        let color = flag.level == .high ? DS.Palette.dangerSoft
                  : (flag.level == .caution ? DS.Palette.warningSoft : DS.Palette.textSecondary)
        return HStack(spacing: DS.Space.xs) {
            Image(systemName: flag.level == .high ? "exclamationmark.triangle.fill" : "exclamationmark.circle")
                .font(.system(size: mvFont9))
            Text(flag.label).font(.system(size: fontChipLabel, weight: .semibold))
        }
        .foregroundStyle(color)
        .modifier(IdeaChipChrome(tint: color))
        .accessibilityLabel("Risk: \(flag.label)")
    }

    private var backtestTitle: String {
        if store.isBacktesting { return "Backtesting \(store.backtestSymbol ?? "")… (5y, walk-forward)" }
        if let s = store.backtestSymbol { return "Backtest: \(s) · 5y walk-forward" }
        return "Backtest"
    }

    // MARK: Idea detail sheet

    // Pre-trade gate verdict block for the detail sheet (go / caution / no-go + checks).
    @ViewBuilder private func tradeGateView(_ v: TradeGateVerdict) -> some View {
        let color: Color = v.decision == .blocked ? DS.Palette.dangerSoft
            : (v.decision == .caution ? DS.Palette.warningSoft : DS.Palette.successSoft)
        let icon = v.decision == .blocked ? "xmark.octagon.fill"
            : (v.decision == .caution ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: mvFont13)).foregroundStyle(color)
                Text("Pre-trade gate — \(v.decision.rawValue)").font(.system(size: mvFont12, weight: .bold)).foregroundStyle(color)
                Spacer()
            }
            ForEach(v.checks.indices, id: \.self) { i in
                let c = v.checks[i]
                let cc: Color = c.level == .fail ? DS.Palette.dangerSoft : (c.level == .warn ? DS.Palette.warningSoft : DS.Palette.successSoft)
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: c.level == .fail ? "xmark" : (c.level == .warn ? "exclamationmark" : "checkmark"))
                        .font(.system(size: mvFont9, weight: .bold)).foregroundStyle(cc).frame(width: 10)
                    Text(c.label).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(v.caveat).font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(color.opacity(0.3), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel({ () -> String in
            var label = "Pre-trade gate: \(v.decision.rawValue). \(v.fails) failed, \(v.warns) warnings, \(v.passes) passed."
            let nonPassing = v.checks.filter { $0.level != .pass }.map { $0.label }
            if !nonPassing.isEmpty {
                label += " Failed or warned: \(nonPassing.joined(separator: ". "))."
            }
            return label
        }())
    }

    // MARK: - Full plan text helper (item 4 — honesty-floor breach fix)
    // Extracts the sheet's "Copy plan" text into a private helper so both the
    // sheet button AND the card context-menu "Copy trade plan" produce the same
    // honest, full plan (with caveats, gate verdict, and net R:R) rather than
    // the card's former hand-rolled one-liner that omitted all of those.
    private func decisionSnapshot(for idea: StockSageIdea) -> StockSageDecisionSnapshot {
        StockSageDecisionSnapshotBuilder.build(idea: idea, holds: velocityHolds,
            calibration: store.convictionCalibration, earnings: store.earnings, liquidity: store.liquidity,
            account: parsedAccount, riskFraction: parsedRiskFraction, regime: store.regime,
            fxRatesToUSD: sizingFXRates(for: [idea.symbol]))
    }

    private func currentPlanIdea(for selected: StockSageIdea) -> StockSageIdea {
        // A sheet/context menu holds a value snapshot. Re-resolve before copying so
        // disconnects, newer quotes and quote withdrawals cannot leave stale cost inputs.
        store.ideas.first { $0.id == selected.id } ?? selected.withNBBO(nil)
    }

    private func fullPlanText(for selected: StockSageIdea) -> String {
        let idea = currentPlanIdea(for: selected)
        let now = Date()
        let draft = StockSageTradePlan.draftOnlyStatus(symbol: idea.symbol,
            priceAsOf: idea.priceAsOf, isSample: store.isSampleData, now: now)
        let a = idea.advice
        let snapshot = decisionSnapshot(for: idea)
        let copyGate: TradeGateVerdict? = {
            guard a.action == .buy || a.action == .strongBuy else { return nil }
            return snapshot.gate
        }()
        // EXPORT-W4-1: auto-skip blocked setups in copied plan output so a blocked idea is never
        // exported as an actionable order checklist from the detail sheet.
        if let gate = copyGate, gate.decision == .blocked {
            let failLabels = gate.checks.filter { $0.level == .fail }.map(\.label)
            let warnLabels = gate.checks.filter { $0.level == .warn }.map(\.label)
            var blocked = "Copy plan skipped — \(idea.symbol) is currently BLOCKED by the pre-trade gate."
            if !failLabels.isEmpty { blocked += "\nFAIL: " + failLabels.joined(separator: "; ") }
            if !warnLabels.isEmpty { blocked += "\nWARN: " + warnLabels.joined(separator: "; ") }
            blocked += "\nNo order plan exported. Fix the gate failures, then copy again."
            if let draft { blocked = draft + "\n" + blocked }
            return blocked
        }
        if let draft { return draft }
        let riskFlags = StockSageRiskFlags.flags(
            action: a.action, conviction: a.conviction, symbol: idea.symbol,
            earnings: store.earnings[idea.symbol.uppercased()],
            precheck: store.precheck[idea.symbol.uppercased()],
            regimeIsStale: store.regimeIsStale, hasRegime: store.regime != nil,
            liquidityTier: store.liquidity[idea.symbol.uppercased()]?.tier)
        let rr = a.stopPrice.flatMap { s in
            a.targetPrice.flatMap { t in StockSageRewardRisk.assess(entry: idea.price, stop: s, target: t) }
        }
        let size = snapshot.positionSize
        let planLadder: PartialLadder? = {
            guard let stop = a.stopPrice, let target = a.targetPrice else { return nil }
            return StockSagePartialLadder.levels(entry: idea.price, stop: stop, target: target, rungs: 3)
        }()
        let planChandelier: Double? = store.trailingStop[idea.symbol.uppercased()]?.level
        var plan = StockSageTradePlan.text(symbol: idea.symbol, market: idea.market, price: idea.price,
                                           advice: a, rewardRisk: rr, size: size, flags: riskFlags,
                                           ladder: planLadder, chandelierLevel: planChandelier,
                                           priceAsOf: idea.priceAsOf, isSample: store.isSampleData, now: now)
        plan = "Rules-based trade plan — not the AI badge or an AI-generated order.\n" + plan
        if let tickNote = StockSageTickSize.placeabilityNote(symbol: idea.symbol, entry: idea.price,
                                                             stop: a.stopPrice, target: a.targetPrice) {
            plan += "\n⚠ " + tickNote
        }
        if a.stopPrice != nil, size == nil {
            let unavailableFX = StockSagePositionSizer.rawQuoteUnitToUSD(symbol: idea.symbol,
                                                                       fxRatesToUSD: sizingFXRates(for: [idea.symbol])) == nil
            plan += "\nSize: " + (unavailableFX ? StockSagePositionSizer.unavailableFXMessage : "enter a valid account size and risk % to size this trade.")
        }
        let (finRate, finDays) = StockSageExpectedValue.financingCostInputs(for: idea)
        if a.stopPrice != nil, a.targetPrice != nil {
            if let ne = snapshot.netEdge {
                let financingNote = StockSageExpectedValue.financingNoteSuffix(rate: finRate, days: finDays)
                let costLabel = StockSageNetEdge.costsDisplayLabel(forSymbol: idea.symbol,
                                                                   advDollar: store.liquidity[idea.symbol.uppercased()]?.avgDollarVolume, nbbo: idea.nbbo)
                let optimismNote = StockSageNetEdge.costsOptimismSentence(forSymbol: idea.symbol,
                                                                          advDollar: store.liquidity[idea.symbol.uppercased()]?.avgDollarVolume)
                plan += String(format: "\nNet R:R (after estimated costs%@): %.1f:1 (gross %.1f:1)",
                               financingNote, ne.netRR, ne.grossRR)
                plan += "\nBase cost inputs: " + costLabel
                if let optimismNote { plan += "\n  ⚠ " + optimismNote }
                if let note = snapshot.costSizeNote { plan += "\n" + note }
                if let be = ne.breakEvenWinRate {
                    plan += String(format: " — needs >%.1f%% win-rate net", be * 100)
                }
            }
        }
        // Gate: buy-family only, matching the on-screen gate chip (sell/reduce gets no gate line).
        if a.action == .buy || a.action == .strongBuy {
            if let gate = copyGate {
                plan += "\nPre-trade gate: \(gate.decision.rawValue)"
                let failLabels = gate.checks.filter { $0.level == .fail }.map(\.label)
                let warnLabels = gate.checks.filter { $0.level == .warn }.map(\.label)
                if !failLabels.isEmpty { plan += "\n  FAIL: " + failLabels.joined(separator: "; ") }
                if !warnLabels.isEmpty { plan += "\n  WARN: " + warnLabels.joined(separator: "; ") }
            } else {
                plan += "\nPre-trade gate: not evaluated — enter risk % to see the verdict."
            }
        }
        if let stop = a.stopPrice, let acct = parsedAccount, let ps = size {
            let gapSide: TradeSide = (a.action == .sell || a.action == .reduce) ? .short : .long
            let usdFactor = usdAmount(1, symbol: idea.symbol) ?? 1
            if let gap = StockSageGapRisk.scenario(side: gapSide, entry: idea.price, stop: stop,
                                                   shares: Double(ps.shares), gapPct: 0.20, accountEquity: acct / usdFactor) {
                plan += "\n⚠ " + gap.verdict
            }
        }
        let exportFX = fxRatesToUSD
        let exportHoldings = portfolio.positions.compactMap { p -> (symbol: String, value: Double)? in
            guard let rate = exportFX[conversionCurrencyForSymbol(p.symbol)],
                  let mark = currentPrice(p.symbol) else { return nil }
            return (symbol: p.symbol,
                    value: holdingValue(p.symbol, perShare: mark, shares: p.shares) * rate)
        }
        if exportHoldings.count != portfolio.positions.count {
            plan += "\nConcentration unavailable: some holdings lack a usable real quote or FX rate."
        } else if !exportHoldings.isEmpty {
            let bookTotal = exportHoldings.reduce(0) { $0 + $1.value }
            let sizedNotional = size.map { StockSageCurrency.majorUnitValue(symbol: idea.symbol, rawValue: $0.notional) }
            let addValue = StockSageWhatIf.proposedAddValue(sizedNotional: sizedNotional, account: parsedAccount, bookTotal: bookTotal)
            let sectorImpact = StockSageWhatIf.addingHolding(symbol: idea.symbol, addedValue: addValue,
                                                             to: exportHoldings, classify: StockSageSector.sector)
            if sectorImpact.isWarning { plan += "\nBy sector — " + sectorImpact.note }
        }
        if let held = StockSagePortfolio.holding(for: idea.symbol, in: portfolio.positions) {
            let pct = held.unrealizedPct(vs: idea.price)
            var line = "Held: \(numString(held.shares)) sh @ \(adaptivePrice(held.costBasis)) (avg cost)"
            if let pct {
                let up = pct >= 0
                line += " · \(up ? "+" : "")\(String(format: "%.1f", pct))% vs avg cost"
            }
            plan += "\n" + line
        }
        if let jh = StockSageJournal.history(for: idea.symbol, in: journal.trades) {
            let up = jh.totalR >= 0
            plan += "\n" + String(format: "Journal: %d closed on this name · realized %@%.1fR total%@",
                                   jh.count, up ? "+" : "", jh.totalR,
                                   jh.rDefinedCount != jh.count ? " (R defined on \(jh.rDefinedCount))" : "")
        }
        return plan
    }

    @ViewBuilder
    private func planNumericsMetrics(_ idea: StockSageIdea, a: TradeAdvice) -> some View {
        ideaMetric("Price", adaptivePrice(idea.price), flash: idea.price)
        if let s = a.stopPrice {
            // Signed distance-to-invalidation, same convention as the board card/best-opportunity
            // card: raw (stop/price − 1)×100, negative for longs, positive for shorts, no abs().
            if idea.price > 0 {
                let stopDistPct = (s / idea.price - 1) * 100
                ideaMetric("Stop", "\(adaptivePrice(s)) (\(String(format: "%+.1f%%", stopDistPct)) to stop)", color: DS.Palette.dangerSoft)
            } else {
                ideaMetric("Stop", adaptivePrice(s), color: DS.Palette.dangerSoft)
            }
        }
        if let t = a.targetPrice { ideaMetric("Target", adaptivePrice(t), color: DS.Palette.successSoft) }
        // "Base size" = raw half-Kelly before regime/vol/correlation adjustments.
        if a.suggestedWeight > 0 {
            ideaMetric("Base size", String(format: "%.1f%%", a.suggestedWeight * 100), color: .primary)
                .explain(Self.sizeMetricHelp)
        }
        Spacer(minLength: 0)
    }

    private var ideaDetailCloseButton: some View {
        Button { selectedIdea = nil } label: {
            Image(systemName: "xmark.circle.fill").font(.system(size: mvFont18)).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain).touchHitArea().help("Close (Esc)").accessibilityLabel("Close")
        .accessibilityIdentifier("idea.detail.close")
        .keyboardShortcut(.cancelAction)
    }

    private func ideaDetailFooter(_ idea: StockSageIdea, snapshot: StockSageDecisionSnapshot) -> some View {
        let a = idea.advice
        let actionLayout = workspaceTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Space.sm))
            : AnyLayout(HStackLayout(spacing: DS.Space.sm))
        return VStack(spacing: 0) {
            Divider()
            VStack(spacing: 6) {
                // ── Button row ──
                actionLayout {
                    if isLoggableIdea(a.action) {
                        Button { prefillTradeFromIdea(idea) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "square.and.pencil").font(.system(size: mvFont11, weight: .semibold))
                                Text("Log trade").font(.system(size: mvFont11_5, weight: .semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: Self.barPinsLabelWidth, vertical: false)
                                    .minimumScaleFactor(0.75)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(DS.Palette.accent.opacity(0.9), in: Capsule())
                        }
                        .buttonStyle(LuxPressStyle())
                        .help("Prefill the trade journal with this idea's direction, entry, stop and target")
                        .accessibilityIdentifier("journal.log.ideaDetail")
                    }

                    Button {
                                                    PlatformClipboard.copy(fullPlanText(for: idea))
                        planCopied = true
                        Task { try? await Task.sleep(for: .seconds(2)); planCopied = false }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: planCopied ? "checkmark" : "doc.on.clipboard")
                                .font(.system(size: mvFont11, weight: .semibold))
                                .contentTransition(.symbolEffect(.replace))
                            // Fixed-width frame so the capsule width stays stable when the
                            // label transitions from "Copy plan" (9 chars) to "Copied" (6).
                            // iPhone: icon only. With all four labels present the bar could
                            // only fit by truncating every one ("Log t…", "Copy…", "Backt…"),
                            // which is worst for the PRIMARY action. Dropping the two
                            // secondary labels buys "Log trade" its full text; the
                            // checkmark symbol transition still signals the copy landed,
                            // and .help + accessibilityLabel carry the name for VoiceOver.
                            if Self.barPinsLabelWidth || workspaceTypeSize.isAccessibilitySize {
                                Text(planCopied ? "Copied" : "Copy plan")
                                    .font(.system(size: mvFont11_5, weight: .semibold))
                                    .frame(minWidth: 58, alignment: .leading)
                                    .lineLimit(1).fixedSize()
                                    .contentTransition(.opacity)
                            }
                        }
                        .foregroundStyle(.white).padding(.horizontal, 11).padding(.vertical, 6)
                        .background(DS.Palette.surface, in: Capsule())
                        .overlay(Capsule().stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                    }
                    .buttonStyle(LuxPressStyle())
                    .help("Copy a trade plan only with a verified quote no more than 60 seconds old. Otherwise copy a draft status; blocked setups remain gate-status only.")
                    // Explicit label: on iPhone this button is icon-only, so the Text no
                    // longer supplies VoiceOver's name (it would fall back to the symbol).
                    .accessibilityLabel(planCopied ? "Plan copied" : "Copy plan")

                    PlanShareButton(planText: fullPlanText(for: idea), symbol: idea.symbol,
                                    priceAsOf: currentPlanIdea(for: idea).priceAsOf,
                                    isSample: store.isSampleData, iconSize: mvFont11)

                    Button { Task { await store.runBacktest(symbol: idea.symbol) } } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "clock.arrow.circlepath").font(.system(size: mvFont11, weight: .semibold))
                            // iPhone: icon only — see the Copy-plan note above.
                            if Self.barPinsLabelWidth || workspaceTypeSize.isAccessibilitySize {
                                Text("Backtest 5y").font(.system(size: mvFont11_5, weight: .semibold))
                                    .lineLimit(1).fixedSize()
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(DS.Palette.surface, in: Capsule())
                        .overlay(Capsule().stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                    }
                    .buttonStyle(LuxPressStyle()).disabled(store.isBacktesting)
                    .help("Run a 5-year backtest of the advisor's rules on this symbol — results appear in the Evidence section")
                    // Explicit label: icon-only on iPhone (see Copy plan).
                    .accessibilityLabel("Backtest 5 years")

                    if !workspaceTypeSize.isAccessibilitySize { Spacer(minLength: 0) }

                    // ── Verdict chip — buy-family only (gate doesn't exist for Hold/Avoid) ──
                    if a.action == .buy || a.action == .strongBuy {
                        if let chipGate = snapshot.gate {
                            let chipColor: Color = chipGate.decision == .clear ? DS.Palette.successSoft
                                : (chipGate.decision == .caution ? DS.Palette.warningSoft : DS.Palette.dangerSoft)
                            let chipIcon = chipGate.decision == .clear ? "checkmark.shield.fill"
                                : (chipGate.decision == .caution ? "exclamationmark.triangle.fill" : "xmark.shield.fill")
                            let chipCompact = chipGate.decision == .clear ? "Clear"
                                : (chipGate.decision == .caution ? "Caution" : "Blocked")
                            // Font reverted to mvFont9 (NOT fontChipLabel, unlike every other chip on
                            // this surface): offscreen layout measurement at the 440pt sheet floor
                            // (392pt inner width) found the three CTA buttons incompressible at
                            // 97+100+110 + 4×10 gaps = 347pt, leaving only 45pt for this chip — an
                            // ideal width of 87pt at 10pt vs 80pt at 9pt. The 9→10pt bump moved the
                            // fit threshold ~7pt narrower and worsened truncation risk on the exact
                            // row that exists to surface a do-not-trade verdict.
                            Label(chipCompact, systemImage: chipIcon)
                                .font(.system(size: mvFont9, weight: .semibold))
                                .foregroundStyle(chipColor)
                                .lineLimit(1)
                                .layoutPriority(1)
                                .help("\(chipGate.decision.rawValue) — \(chipGate.caveat)")
                                .accessibilityLabel("Pre-trade gate: \(chipGate.decision.rawValue)")
                        } else {
                            Label("Risk %", systemImage: "questionmark.circle")
                                .font(.system(size: mvFont9, weight: .semibold))
                                .foregroundStyle(DS.Palette.textSecondary)
                                .lineLimit(1)
                                .layoutPriority(1)
                                .help("Enter risk % to see the pre-trade gate verdict.")
                                .accessibilityLabel("Pre-trade gate: risk percent not set")
                        }
                    }
                }
                Text(a.caveat).font(.system(size: fontCaveat)).foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("idea.detail.caveat")
            }
            .padding(.horizontal, workspaceTypeSize.isAccessibilitySize ? 0 : DS.Space.xl)
            .padding(.vertical, DS.Space.sm)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
            // Frosted pinned bar (macOS 27 overhaul): the textbook material case —
            // a floating bar the evidence content scrolls beneath. Background-only
            // change: the visually-QA'd 440pt width budgets above are untouched.
            .background(.ultraThinMaterial)
        }
    }

    private func ideaDetailSheet(_ selected: StockSageIdea) -> some View {
        let idea = store.ideas.first { $0.id == selected.id } ?? selected.withNBBO(nil)
        let a = idea.advice
        let snapshot = decisionSnapshot(for: idea)
        let detailVM = snapshot.detailViewModel
        let hasEarningsWarning = detailVM.hasEarningsWarning
        let hasFloorWarning = detailVM.hasFloorWarning
        // Hoist riskFlags for the chips row and CTA bar: shared in ideaDetailSheet only.
        // fullPlanText(for:) recomputes its own riskFlags from the same store inputs so the
        // card context-menu "Copy trade plan" path works with no sheet alive.
        let riskFlags = StockSageRiskFlags.flags(
            action: a.action, conviction: a.conviction, symbol: idea.symbol,
            earnings: store.earnings[idea.symbol.uppercased()],
            precheck: store.precheck[idea.symbol.uppercased()],
            regimeIsStale: store.regimeIsStale, hasRegime: store.regime != nil,
            liquidityTier: store.liquidity[idea.symbol.uppercased()]?.tier)
        let heading = Group {
            VStack(alignment: .leading, spacing: 2) {
                Text(idea.symbol).font(.system(size: fontSheetTitle, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                if let n = StockSageTadawulNames.displayLine(for: idea.symbol) {
                    Text(n).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                // Same cohort-tag strip as the card, so the two surfaces name a sector
                // identically. Here it also reclaims a wrapped second line at the very
                // top of the sheet, above the chart.
                Text(Self.phoneMarketLabel(idea.market)).font(.caption).foregroundStyle(.secondary)
                    .accessibilityLabel(idea.market)
                if let w = StockSageWithholdingNote.note(for: idea.symbol) {
                    Text("Dividends: 30% US withholding applies")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                        .help(w)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(idea.symbol)\(StockSageTadawulNames.name(for: idea.symbol).map { ", \($0.english)" } ?? ""), \(idea.market)")
            .accessibilityIdentifier("idea.detail.identity")
        }
        // House pattern: ScrollViewReader is the outer view; ScrollView is its content.
        // ScrollViewReader outside, ScrollView inside — the proxy stays available to .onChange and the
        // proxy is available to modifiers (.onChange) placed on the ScrollView itself.
        return ScrollViewReader { proxy in
            ScrollView {
            VStack(alignment: .leading, spacing: IdeaSpace.section) {

                // ── 1. Header (symbol / market / action badge / prev-next nav) ──────
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: DS.Space.sm) {
                        heading
                        Spacer(minLength: DS.Space.sm)
                        StockSageAIBadge(idea: idea, store: store)
                        sheetNavControls(idea)
                        ideaDetailCloseButton
                    }
                    VStack(alignment: .leading, spacing: DS.Space.sm) {
                        HStack(alignment: .top, spacing: DS.Space.sm) {
                            heading
                            Spacer(minLength: DS.Space.sm)
                            ideaDetailCloseButton
                        }
                        StockSageAIBadge(idea: idea, store: store)
                        sheetNavControls(idea)
                    }
                }
                .id("sheetTopAnchor")

                StockSageAIAssessmentPanel(idea: idea, store: store)
                StockSageNBBOView(symbol: idea.symbol)

                // Sparkline
                if idea.spark.count >= 2 {
                    let trend = Self.sparkTrend(idea.spark)
                    let overlayDomain: (lo: Double, hi: Double)? = {
                        guard let stop = idea.advice.stopPrice, let target = idea.advice.targetPrice else { return nil }
                        return SparkSeries.domain(idea.spark, extending: [stop, target, idea.price])
                    }()
                    Sparkline(values: idea.spark, domain: overlayDomain)
                        .stroke(Self.sparkColor(idea.spark), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .frame(height: 64)
                        .overlay(tradePlanOverlay(idea, domain: overlayDomain))
                        // L4 dedup (critique fleet #1): the trade-plan overlay itself is
                        // .accessibilityHidden + .allowsHitTesting(false), so its own .help was
                        // dead (never hit-testable) and its .accessibilityLabel was dead (never
                        // reachable by VoiceOver) — both deleted from tradePlanOverlay. .help moved
                        // here, onto this hit-testable container, gated on overlayDomain != nil (the
                        // overlay's own all-or-nothing render condition) so the tooltip never claims
                        // an overlay that isn't drawn.
                        .help(overlayDomain != nil
                              ? "Trade plan overlay: stop/target lines and the latest-close marker — see \u{201C}Stop & Target computed\u{201D} below."
                              : "")
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Price sparkline, \(trend.summary), high \(adaptivePrice(idea.spark.max() ?? 0)), low \(adaptivePrice(idea.spark.min() ?? 0))")
                    let extreme = idea.recentExtreme ?? .neither
                    let extremeSpan = idea.recentExtremeSpan ?? idea.spark.count
                    if extreme != .neither {
                        Text(extreme == .atHigh ? "At \(extremeSpan)-day high" : "At \(extremeSpan)-day low")
                            .font(.system(size: fontChipLabel, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .help("Latest close is the highest/lowest of the last \(extremeSpan) daily closes — context, not a buy/sell signal.")
                            .accessibilityLabel(extreme == .atHigh ? "At the high of the last \(extremeSpan) days" : "At the low of the last \(extremeSpan) days")
                    }
                }

                // Conviction meter + honesty caption
                signalBlocks(a.conviction, color: a.action == .avoid ? DS.Palette.textSecondary : actionColor(a.action))
                    .help(store.convictionCalibration.map { cal in
                        cal.method == .identity
                        ? "Signal strength — a rules-based score; win-rate currently ASSUMED — conviction, capped at the conservative ~\(StockSageExpectedValue.assumedWinBandLabel) prior when the sample is too thin to validate out-of-sample, is used as the win probability (identity floor), not measured from outcomes."
                        : "Signal strength — a rules-based score; win-rate \(cal.method == .platt ? "fitted" : "measured") from \(cal.sampleSize) realized trades."
                    } ?? "Signal strength — a rules-based score, not a probability. Estimated win-rate range ~\(StockSageExpectedValue.assumedWinBandLabel), not a forecast.")
                Text("Signal strength \(Int(a.conviction * 100)) · \(a.regime.rawValue)")
                    .font(.caption).foregroundStyle(.secondary)
                Text("How many rules agree — NOT a win probability.")
                    .font(.system(size: fontCaveat, weight: .medium))
                    .foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)

                // ── 2. Risk-flag chips row ───────────────────────────────────────────
                // riskFlags is hoisted for the chips row and the CTA bar (see comment above).
                if !riskFlags.isEmpty {
                    HStack(spacing: IdeaSpace.chipGap) { ForEach(riskFlags) { riskChip($0) } }
                        .fixedSize(horizontal: true, vertical: false)
                        .modifier(HScrollStrip())
                }

                // ── 3 + 4. Earnings warning (buy-family: above gate) + gate + sizer ─
                if a.action == .buy || a.action == .strongBuy {
                    // Earnings severity warning above the gate for buy-family.
                    // Keep ep.isWarning guard — purely a position move, not a logic change.
                    if hasEarningsWarning,
                       let ep = store.earnings[idea.symbol.uppercased()], ep.isWarning {
                        earningsWarningRow(ep)
                    }

                    if let gate = snapshot.gate {
                        tradeGateView(gate)
                    } else {
                        Text("Pre-trade gate: enter risk % to see the verdict.")
                            .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }

                    // ── 5. Position sizer (moved above evidence; gate reads sizerRiskPct
                    //       so proximity makes the dependency legible). ─────────────────────────
                    positionSizerPanel(idea)

                    // Concentration-in-disguise: warn if this idea moves in lockstep with
                    // something already held (series sourced from the ideas board's sparklines).
                    // Moved into Context section below; kept in buy-guard.
                }
                // sd#D: sell/reduce ideas also have stopPrice and benefit from the sizer's
                // short-side leverage/liquidation display. Show the sizer for non-buy actions
                // immediately after the buy-guard so it never renders twice for one idea
                // (buy-guard already calls positionSizerPanel inside). The sizer's own
                // stopPrice guard hides it for Hold/Avoid (no stop → nothing rendered).
                if !(a.action == .buy || a.action == .strongBuy) { positionSizerPanel(idea) }

                // "Own it" awareness: held-context line right after the Position-size block,
                // for every idea (not gated on stopPrice, so it survives even for Hold/Avoid
                // where positionSizerPanel renders nothing). No special-casing for sell-family —
                // same line for every action, since a held position matters most for exit reads.
                if let held = StockSagePortfolio.holding(for: idea.symbol, in: portfolio.positions) {
                    let pct = held.unrealizedPct(vs: idea.price)
                    HStack(spacing: 4) {
                        Text("Held: \(numString(held.shares)) sh @ \(adaptivePrice(held.costBasis)) (avg cost)")
                            .font(.system(size: mvFont9)).foregroundStyle(.secondary)
                        if let pct {
                            let up = pct >= 0
                            Text("· \(up ? "+" : "")\(String(format: "%.1f", pct))% vs avg cost")
                                .font(.system(size: mvFont9)).foregroundStyle(up ? DS.Palette.successSoft : DS.Palette.dangerSoft)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }

                if let jh = StockSageJournal.history(for: idea.symbol, in: journal.trades) {
                    let up = jh.totalR >= 0
                    Text(String(format: "Journal: %d closed on this name · realized %@%.1fR total%@",
                                jh.count, up ? "+" : "", jh.totalR,
                                jh.rDefinedCount != jh.count ? " (R defined on \(jh.rDefinedCount))" : ""))
                        .font(.system(size: mvFont9))
                        .foregroundStyle(up ? DS.Palette.successSoft : DS.Palette.dangerSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { planNumericsMetrics(idea, a: a) }
                    VStack(alignment: .leading, spacing: IdeaSpace.stack) {
                        HStack(spacing: 14) {
                            ideaMetric("Price", adaptivePrice(idea.price), flash: idea.price)
                            if let s = a.stopPrice {
                                if idea.price > 0 {
                                    let stopDistPct = (s / idea.price - 1) * 100
                                    ideaMetric("Stop", "\(adaptivePrice(s)) (\(String(format: "%+.1f%%", stopDistPct)) to stop)", color: DS.Palette.dangerSoft)
                                } else {
                                    ideaMetric("Stop", adaptivePrice(s), color: DS.Palette.dangerSoft)
                                }
                            }
                        }
                        HStack(spacing: 14) {
                            if let t = a.targetPrice { ideaMetric("Target", adaptivePrice(t), color: DS.Palette.successSoft) }
                            // "Base size" = raw half-Kelly before regime/vol/correlation adjustments.
                            if a.suggestedWeight > 0 {
                                ideaMetric("Base size", String(format: "%.1f%%", a.suggestedWeight * 100), color: .primary)
                                    .explain(Self.sizeMetricHelp)
                            }
                        }
                    }
                }
                if a.suggestedWeight > 0, store.regime != nil {
                    Text(store.regimeIsStale
                         ? "Regime size uses a STALE regime read — re-gauge the regime for a current number."
                         : "Regime size = base × the regime's risk bias — a gauge, not a forecast; green = a de-risking cut.")
                        .font(.caption2)
                        .foregroundStyle(store.regimeIsStale ? DS.Palette.warningSoft : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                sizingBrakeWaterfall(idea)
                // Concentration check against the book already held — placed ABOVE the insider
                // row deliberately: a risk warning outranks an information row.
                holdingOverlapRow(idea)
                if detailEvidence.symbol == idea.symbol {
                    insiderRow()
                    // Form 4 says who traded; 8-K says what the company announced.
                    disclosureRow()
                    if detailEvidence.benzingaLoading {
                        ProgressView("Capturing Benzinga evidence…").controlSize(.small)
                    } else if let captured = detailEvidence.benzinga {
                        StockSageBenzingaEvidenceView(capturedSnapshot: captured)
                    } else {
                        Text("Benzinga evidence not captured for this detail selection.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let stop = a.stopPrice, let target = a.targetPrice,
                   let rr = StockSageRewardRisk.assess(entry: idea.price, stop: stop, target: target) {
                    let c = rr.quality == .strong ? DS.Palette.successSoft
                          : (rr.quality == .poor ? DS.Palette.warningSoft : DS.Palette.textSecondary)
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "scalemass.fill").font(.system(size: mvFont11)).foregroundStyle(c)
                        Text(rr.note).font(.caption2).foregroundStyle(c).fixedSize(horizontal: false, vertical: true)
                    }
                }
                // DEG-03: as-of cue used to be gated on stop+target, so Hold/Avoid sheets (no plan
                // numerics) rendered scan-time claims (own-it %, extreme chip, journal) with ZERO
                // staleness context. Render whenever generatedAt resolves — nil generatedAt
                // (older/test-built ideas) → no note, never a fabricated timestamp — with the
                // Stop & Target clause (exact wording preserved) only when both prices exist.
                // Round-3: when the PRICE itself isn't from today (cache-served on a
                // weekend/offline — see StockSageIdea.priceAsOf), swap in a "not live" wording
                // instead of the analysis-time clause, so the sheet never implies a just-now
                // live quote for a stale cached price. nil priceAsOf ⇒ unknown, falls through to
                // the existing analysis-time wording unchanged (never a false "not live" label).
                if let generatedAt = idea.generatedAt {
                    let staleAsOf = Self.staleAsOfPrice(idea.priceAsOf, now: displayDate)
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "clock.badge.exclamationmark").font(.system(size: mvFont11)).foregroundStyle(.secondary)
                        Text(staleAsOf.map { "Price as of \($0.formatted(.relative(presentation: .named))) — not live." }
                             ?? (a.stopPrice != nil && a.targetPrice != nil
                                ? "Stop & Target computed at \(generatedAt.formatted(.relative(presentation: .named))) — recalculate before entry."
                                : "Analyzed \(generatedAt.formatted(.relative(presentation: .named))).")
                        )
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                // Multi-timeframe row promoted next to plan numerics (was at position 22).
                if let mtf = store.multiTimeframe[idea.symbol.uppercased()] {
                    HStack(spacing: DS.Space.sm) {
                        Image(systemName: mtf.aligned ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: mvFont12)).foregroundStyle(mtf.aligned ? DS.Palette.successSoft : DS.Palette.warningSoft)
                        Text("Daily \(mtf.daily.rawValue) · Weekly \(mtf.weekly.rawValue)")
                            .font(.caption).foregroundStyle(.white)
                        Spacer()
                    }
                    Text(mtf.note).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else if ToolPolicy.isExternalAllowed
                           && !ProcessInfo.processInfo.arguments.contains("--qa")
                           && !mtfFetchCompleted.contains(idea.symbol.uppercased()) {
                    // Fetch is in progress — show spinner. Once the .task marks the symbol in
                    // mtfFetchCompleted the spinner is replaced by the unavailable fallback below,
                    // preventing a permanent spinner on network fetch failure.
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small).tint(DS.Palette.accent)
                        Text("Checking the weekly timeframe…").font(.caption2).foregroundStyle(.secondary)
                    }
                } else {
                    // Either external access is off, --qa is set, OR the fetch completed without
                    // writing data (network failure / no history). All three paths land here.
                    Text("Weekly timeframe unavailable.").font(.caption2).foregroundStyle(.secondary)
                }

                // ── 7. "Why" rationale (moved above evidence pile) ────────
                if !a.rationale.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Why").font(.system(size: fontSectionHeader, weight: .semibold)).foregroundStyle(.white)
                        ForEach(Array(a.rationale.enumerated()), id: \.offset) { _, reason in
                            HStack(alignment: .top, spacing: 6) {
                                // Not tokenized: a fixed-size decorative bullet glyph (accessibilityHidden),
                                // not a label — Dynamic-Type scaling here would misalign it against the
                                // adjacent .caption text instead of conveying any information.
                                Image(systemName: "circle.fill").font(.system(size: 4)).foregroundStyle(.secondary).padding(.top, 6)
                                    .accessibilityHidden(true)   // decorative bullet
                                Text(reason).font(.caption).foregroundStyle(DS.Palette.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Why: \(a.rationale.joined(separator: ". "))")
                }

                // ── 8. Evidence: net-cost, EV + calibration tag, velocity/floor, backtest ─
                // "Evidence" header + Divider mirrors "Why" / "Exit plan" / "Context" treatment.
                // Gated on stop+target OR an active backtest panel — so a stop-less idea with a
                // running backtest doesn't render the backtest panel header-less between Why and Context.
                if (a.stopPrice != nil && a.targetPrice != nil) || store.backtestSymbol == idea.symbol {
                    Divider().opacity(0.2)
                    Text("Evidence").font(.system(size: fontSectionHeader, weight: .semibold)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                }
                if a.stopPrice != nil, a.targetPrice != nil {
                    let (finRate, finDays) = StockSageExpectedValue.financingCostInputs(for: idea)
                    if let ne = snapshot.netEdge {
                        let c = ne.costErodesEdge ? DS.Palette.warningSoft : DS.Palette.textSecondary
                        let financingNote = StockSageExpectedValue.financingNoteSuffix(rate: finRate, days: finDays)
                        // The label uses the same NBBO as the net figure. Crypto retains its
                        // existing display-only tier band and separate optimism disclosure.
                        let costLabel = StockSageNetEdge.costsDisplayLabel(forSymbol: idea.symbol, advDollar: store.liquidity[idea.symbol.uppercased()]?.avgDollarVolume, nbbo: idea.nbbo)
                        let costNote = StockSageNetEdge.costsDisplayNote(forSymbol: idea.symbol, advDollar: store.liquidity[idea.symbol.uppercased()]?.avgDollarVolume)
                        let pre = "After estimated costs\(financingNote) (\(costLabel) base legs): "
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "scissors").font(.system(size: mvFont11)).foregroundStyle(c)
                            // Gross→net fusion (UI wave #1): when both resolve, render as ONE Text unit
                            // — gross at reduced opacity, net at full — so they can't be read as two
                            // independent numbers. nil/non-positive net path is byte-identical to before.
                            (ne.netRR > 0
                                ? grossToNetText(
                                    prefix: pre + "R:R ", grossLabel: String(format: "%.1f:1 (gross)", ne.grossRR),
                                    netLabel: String(format: "%.1f:1 (net)", ne.netRR),
                                    suffix: ". \(ne.verdict)\(costNote)", font: .caption2, color: c)
                                : Text(pre + ne.verdict + costNote).font(.caption2).foregroundStyle(c))
                                .fixedSize(horizontal: false, vertical: true)
                                .help("Nets an asset-class round-trip spread+slippage estimate (crypto widest, FX/large-cap tightest) — and, for a short, the overnight borrow/margin cost of holding the expected duration — out of the reward:risk. Your real costs differ — wide-margin trades barely notice; thin scalps can lose the whole edge.")
                        }
                    }
                }
                if let stop = a.stopPrice, let target = a.targetPrice,
                   let ev = StockSageExpectedValue.ev(conviction: a.conviction, entry: idea.price, stop: stop, target: target, calibration: store.convictionCalibration) {
                    HStack(spacing: 6) {
                        calibrationChip
                    }
                    // UI wave #6: net-edge ledger. Itemizes ONLY the cost granularity
                    // StockSageNetEdge.evaluate() actually exposes — the shipped NetEdge result
                    // folds spread+slippage+taker-fee+financing into ONE aggregate cost
                    // (costPerShare/costAsPctOfReward); it does NOT expose separate legs. So this
                    // renders exactly 3 rows: gross expectancy (ev.evR, same figure as the EV line
                    // above), ONE deduction row labeled with the engine's own "round-trip costs"
                    // terminology (matching the R:R line's "After ~Nbps est. … costs" wording,
                    // ONLY appending the financing note when financingNoteSuffix is non-empty —
                    // never inventing a spread/fee split), and net expectancy (ne.netExpectancyR,
                    // same winProb as ev so the two rows are the same trade). Same cost inputs as
                    // the R:R fusion line above (line ~4983) — can't disagree with it. nil ⇒
                    // nothing new renders (no fabricated ledger).
                    if a.stopPrice != nil, a.targetPrice != nil {
                        let (finRate, finDays) = StockSageExpectedValue.financingCostInputs(for: idea)
                        if let ne = snapshot.netEdge,
                           let netR = ne.netExpectancyR {
                            let financingNote = StockSageExpectedValue.financingNoteSuffix(rate: finRate, days: finDays)
                            // DISPLAY-only band for crypto — see costsDisplayLabel above; same
                            // reasoning, same non-crypto byte-identical fallback.
                            let costLabel = StockSageNetEdge.costsDisplayLabel(forSymbol: idea.symbol, advDollar: store.liquidity[idea.symbol.uppercased()]?.avgDollarVolume, nbbo: idea.nbbo)
                            let deductionLabel = "Round-trip costs (\(costLabel))\(financingNote)"
                            let netColor = netR < 0 ? DS.Palette.dangerSoft : DS.Palette.successSoft
                            let grossLabel = String(format: "Gross expectancy (~%.0f%% est. win × %.1f:1)",
                                                     ev.winProbEstimate * 100, ev.rewardR)
                            let f2MinNote = snapshot.costSizeNote
                            VStack(alignment: .leading, spacing: 3) {
                                ledgerRow(grossLabel, String(format: "%+.2fR", ev.evR), color: .white)
                                    .help(StockSageExpectedValue.caveat)
                                ledgerRow(deductionLabel, String(format: "−%.2fR", ev.evR - netR), color: DS.Palette.textSecondary)
                                ledgerRow("Net expectancy", String(format: "%+.2fR", netR), color: netColor)
                                let cryptoOptimismSentence = StockSageNetEdge.costsOptimismSentence(forSymbol: idea.symbol, advDollar: store.liquidity[idea.symbol.uppercased()]?.avgDollarVolume)
                                if let cryptoOptimismSentence {
                                    Text(cryptoOptimismSentence)
                                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if let f2MinNote {
                                    Text(f2MinNote)
                                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.top, 2)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(String(format: "Gross expectancy %+.2fR (~%.0f%% estimated win rate times %.1f to 1 reward to risk), minus %@, net expectancy %+.2fR",
                                                       ev.evR, ev.winProbEstimate * 100, ev.rewardR, deductionLabel, netR)
                                                + (f2MinNote.map { ". " + $0 } ?? ""))
                        }
                    }
                }
                whyThisRankSection(idea)    
                if let vel = StockSageExpectedValue.velocity(for: idea, holds: velocityHolds, calibration: store.convictionCalibration) {
                    let netVel = snapshot.netVelocity
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: mvFont11)).foregroundStyle(.secondary)
                        // Gross→net fusion (UI wave #1): when both resolve, render as ONE Text unit
                        // — gross at reduced opacity, net at full — so they can't be read as two
                        // independent numbers. nil net path renders the existing gross-only sentence
                        // byte-identically (no arrow, no placeholder).
                        (netVel != nil
                            ? grossToNetText(
                                prefix: "≈ ", grossLabel: String(format: "%+.3fR/day (gross)", vel),
                                netLabel: String(format: "%+.3fR/day (net)", netVel!),
                                suffix: " after est. costs (EV ÷ typical hold) — estimate.", font: .caption2, color: .secondary)
                            : Text(String(format: "≈ %+.3fR/day gross (EV ÷ typical hold) — faster turnover compounds faster. An estimate.", vel))
                                .font(.caption2).foregroundStyle(.secondary))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    let vFloorFlag = StockSageExpectedValue.netCostFloorFlag(for: idea, holds: velocityHolds, calibration: store.convictionCalibration)
                    if hasFloorWarning && vFloorFlag.isDeranked {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.circle").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                            Text(vFloorFlag.badge + String(format: " — net EV/day after est. costs is under %.3fR/day; de-ranked on the velocity board.", StockSageExpectedValue.minNetEVPerDayFloor))
                                .font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                        }
                        .help(String(format: "Net EV/day after est. costs is under %.3fR/day — de-ranked on the velocity board. See the net-cost breakdown above.", StockSageExpectedValue.minNetEVPerDayFloor))
                    }
                }

                // Backtest panel (moved above action buttons so evidence precedes commitment).
                // Anchor for auto-scroll — fires when the run STARTS (backtestSymbol set synchronously).
                // Negative top-padding cancels the ~10px phantom VStack gap (cosmetic).
                Color.clear.frame(height: 0).id("backtestAnchor").padding(.top, -DS.Space.sm)
                if store.backtestSymbol == idea.symbol { backtestPanel }

                // ── 9. "Exit plan" labeled section ───────────────────────────────
                // Simplified to ladder/chandelier only: the regime-size caveat was
                // relocated to directly under the plan-numerics metrics row where it explains
                // the Regime size metric. hasExitPlanContent now guards only the actual exit content.
                //   • scale-out ladder: a.stopPrice != nil && a.targetPrice != nil
                //   • chandelier: store.trailingStop[symbol] != nil
                let hasExitPlanContent: Bool = {
                    if a.stopPrice != nil && a.targetPrice != nil { return true }
                    if store.trailingStop[idea.symbol.uppercased()] != nil { return true }
                    return false
                }()
                if hasExitPlanContent {
                    Divider().opacity(0.2)
                    Text("Exit plan").font(.system(size: fontSectionHeader, weight: .semibold)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                }

                // Scale-out ladder (bell buttons per rung to seed price alerts).
                if let stop = a.stopPrice, let target = a.targetPrice,
                   let ladder = StockSagePartialLadder.levels(entry: idea.price, stop: stop, target: target, rungs: 3) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "stairs").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.textSecondary)
                        VStack(alignment: .leading, spacing: 4) {
                            // Caption + "Arm all 3" button in the same row.
                            HStack(spacing: 8) {
                                Text("Scale-out (⅓ each) — blended +\(String(format: "%.1f", ladder.blendedExitR))R. Banks gains + cuts variance vs all-at-target; assumes each level fills.")
                                    .font(.caption2).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                // "Arm all 3" — loops all rungs through addPriceAlert using the same
                                // level-vs-price direction rule as the per-rung bells. Disabled once
                                // every rung has an existing armed alert (same alreadyArmed predicate).
                                let allArmed: Bool = ladder.rungs.allSatisfy { rung in
                                    let d: PriceAlert.Direction = rung.price > idea.price ? .above : .below
                                    return store.priceAlerts.contains(where: {
                                        $0.isArmed && $0.symbol == idea.symbol.uppercased()
                                        && $0.target == rung.price && $0.direction == d
                                    })
                                }
                                Button {
                                    for rung in ladder.rungs {
                                        let d: PriceAlert.Direction = rung.price > idea.price ? .above : .below
                                        store.addPriceAlert(symbol: idea.symbol, target: rung.price, direction: d)
                                    }
                                } label: {
                                    Text("Arm all 3").font(.system(size: mvFont10, weight: .medium))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(allArmed ? DS.Palette.accentText : DS.Palette.textSecondary)
                                .disabled(allArmed)
                                .help(allArmed
                                      ? "All 3 scale-out price alerts are already armed."
                                      : "Arm price alerts at all 3 scale-out rungs in one tap — same direction rule as the per-rung bells.")
                                .accessibilityLabel(allArmed
                                                    ? "All 3 scale-out price alerts already armed"
                                                    : "Arm all 3 scale-out price alerts")
                            }   // end HStack (caption + Arm all 3)
                            ForEach(ladder.rungs.indices, id: \.self) { i in
                                let rung = ladder.rungs[i]
                                let dir: PriceAlert.Direction = rung.price > idea.price ? .above : .below
                                // Dedup — skip/disable when an identical armed alert already exists
                                // (mirrors the priceAlertsPanel duplicate check at line ~711).
                                // Exact Double equality on rung.price is intentional: it matches
                                // store.addPriceAlert's own dedup; a refreshed quote regenerates
                                // rungs with new prices, re-enabling the bell. (L)
                                let alreadyArmed = store.priceAlerts.contains(where: {
                                    $0.isArmed && $0.symbol == idea.symbol.uppercased()
                                    && $0.target == rung.price && $0.direction == dir
                                })
                                HStack(spacing: 6) {
                                    Text("\(adaptivePrice(rung.price)) (+\(String(format: "%.1f", rung.rMultiple))R)")
                                        .font(.caption2).foregroundStyle(DS.Palette.textSecondary)
                                    Spacer()
                                    Button {
                                        store.addPriceAlert(symbol: idea.symbol, target: rung.price, direction: dir)
                                    } label: {
                                        Image(systemName: alreadyArmed ? "bell.fill" : "bell.badge")
                                            .font(.system(size: mvFont11))
                                            .foregroundStyle(alreadyArmed ? DS.Palette.accentText : .secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(alreadyArmed)
                                    // F: dynamic .help and .accessibilityLabel based on armed state.
                                    .help(alreadyArmed
                                          ? "Price alert already armed at \(adaptivePrice(rung.price))"
                                          : "Alert at \(adaptivePrice(rung.price)) (+\(String(format: "%.1f", rung.rMultiple))R rung)")
                                    .accessibilityLabel(alreadyArmed
                                                        ? "Price alert already armed at \(adaptivePrice(rung.price))"
                                                        : "Set price alert at \(adaptivePrice(rung.price))")
                                }
                            }
                        }
                    }
                }

                // Chandelier / trailing stop exit (moved here from the risk-context area).
                if let ts = store.trailingStop[idea.symbol.uppercased()] {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "arrow.up.forward.circle").font(.system(size: mvFont11)).foregroundStyle(.secondary)
                        Text("Chandelier exit ~\(adaptivePrice(ts.level)) (highest high − \(String(format: "%.0f", ts.multiple))×ATR, \(String(format: "%.0f", ts.distancePct))% below) — a STARTING trailing level; move it up as new highs print, never down. An exit rule, not a target.")
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }

                let clusterResult: (check: ClusterCheck, skipped: Int)? = {
                    guard a.action == .buy || a.action == .strongBuy else { return nil }
                    let candDated = store.precheckDatedReturns[idea.symbol.uppercased()] ?? []
                    let heldDated = portfolio.positions.compactMap { p -> (symbol: String, returns: [(date: Date, ret: Double)])? in
                        guard let dr = store.precheckDatedReturns[p.symbol.uppercased()], !dr.isEmpty else { return nil }
                        return (p.symbol, dr)
                    }
                    return StockSageClusterCheck.checkDated(
                        candidate: idea.symbol, candidateReturns: candDated, holdings: heldDated)
                }()

                // ── 10. "Context" labeled section ────────────────────────────────
                // Gate the Divider+header on whether at least one child will actually render.
                // Derived from the real child guards:
                //   • earnings (non-buy path): action != buy/strongBuy && earnings[symbol]?.isWarning
                //   • asset-class risk note: StockSageGlossary.assetClassRiskNote(symbol) != nil
                //   • portfolio precheck: precheck[symbol]?.verdict != .noHoldings
                //   • what-if concentration: !portfolio.positions.isEmpty
                //   • cluster check: clusterResult != nil (SAME optional the child renders from)
                //   • liquidity: liquidity[symbol] != nil
                //   • seasonality: seasonality[symbol] != nil (inner stat/samples guard in child)
                let hasContextContent: Bool = {
                    let sym = idea.symbol.uppercased()
                    if a.action != .buy && a.action != .strongBuy,
                       let ep = store.earnings[sym], ep.isWarning { return true }
                    if StockSageGlossary.assetClassRiskNote(for: idea.symbol) != nil { return true }
                    if let pc = store.precheck[sym], pc.verdict != .noHoldings { return true }
                    if !portfolio.positions.isEmpty { return true }
                    if clusterResult != nil { return true }
                    if store.liquidity[sym] != nil { return true }
                    if store.seasonality[sym] != nil { return true }
                    return false
                }()
                if hasContextContent {
                    Divider().opacity(0.2)
                    Text("Context").font(.system(size: fontSectionHeader, weight: .semibold)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                }

                // Earnings (sell/reduce path fallback — buy-family earnings already shown above gate).
                if a.action != .buy && a.action != .strongBuy {
                    if let ep = store.earnings[idea.symbol.uppercased()], ep.isWarning {
                        earningsWarningRow(ep)
                    }
                }

                // Asset-class risk note
                if let note = StockSageGlossary.assetClassRiskNote(for: idea.symbol) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.circle.fill").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                        Text(note).font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let pc = store.precheck[idea.symbol.uppercased()], pc.verdict != .noHoldings {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: pc.isWarning ? "exclamationmark.triangle.fill"
                              : (pc.verdict == .notComparable ? "questionmark.circle"
                                 : (pc.verdict == .diversifying ? "checkmark.seal.fill" : "circle.grid.2x2.fill")))
                            .font(.system(size: mvFont11))
                            .foregroundStyle(pc.isWarning ? DS.Palette.danger
                                             : (pc.verdict == .diversifying ? DS.Palette.successSoft : DS.Palette.textSecondary))
                        Text(pc.note).font(.caption2)
                            .foregroundStyle(pc.isWarning ? DS.Palette.dangerSoft : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                let whatIfFX = fxRatesToUSD
                let whatIfHoldings = portfolio.positions.compactMap { p -> (symbol: String, value: Double)? in
                    guard let rate = whatIfFX[conversionCurrencyForSymbol(p.symbol)],
                          let mark = currentPrice(p.symbol) else { return nil }
                    return (symbol: p.symbol,
                            value: holdingValue(p.symbol, perShare: mark, shares: p.shares) * rate)
                }
                if whatIfHoldings.count != portfolio.positions.count {
                    Text("Concentration unavailable: some holdings lack a usable real quote or FX rate.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if !whatIfHoldings.isEmpty {
                    let bookTotal = whatIfHoldings.reduce(0) { $0 + $1.value }
                    let sizedNotional: Double? = {
                        if let stop = a.stopPrice, let acct = parsedAccount, let rf = parsedRiskFraction,
                           let ps = sizedPosition(account: acct, riskFraction: rf, symbol: idea.symbol, entry: idea.price, stop: stop) {
                            // Normalize pence-quoted symbols (.L/.JO) to major-unit value so
                            // the what-if concentration check isn't ~100× overstated.
                            return StockSageCurrency.majorUnitValue(symbol: idea.symbol, rawValue: ps.notional)
                        }
                        return nil
                    }()
                    // Cap to cash actually deployable — the sizer's notional can be leveraged.
                    let addValue = StockSageWhatIf.proposedAddValue(
                        sizedNotional: sizedNotional, account: parsedAccount, bookTotal: bookTotal)
                    let impact = StockSageWhatIf.addingHolding(symbol: idea.symbol, addedValue: addValue, to: whatIfHoldings)
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: impact.isWarning ? "exclamationmark.triangle.fill" : "chart.pie.fill")
                            .font(.system(size: mvFont11)).foregroundStyle(impact.isWarning ? DS.Palette.danger : .secondary)
                        Text(impact.note).font(.caption2)
                            .foregroundStyle(impact.isWarning ? DS.Palette.dangerSoft : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    // Surface a SECTOR concentration warning only when it newly crosses
                    // (the class line above already covers the common case).
                    let sectorImpact = StockSageWhatIf.addingHolding(symbol: idea.symbol, addedValue: addValue,
                                                                     to: whatIfHoldings, classify: StockSageSector.sector)
                    if sectorImpact.isWarning {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.danger)
                            Text("By sector — " + sectorImpact.note).font(.caption2)
                                .foregroundStyle(DS.Palette.dangerSoft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if a.action == .buy || a.action == .strongBuy {
                    let heldDated = portfolio.positions.compactMap { p -> (symbol: String, returns: [(date: Date, ret: Double)])? in
                        guard let dr = store.precheckDatedReturns[p.symbol.uppercased()], !dr.isEmpty else { return nil }
                        return (p.symbol, dr)
                    }
                    let missingSeries = portfolio.positions.count - heldDated.count
                    if let (cc, overlapSkipped) = clusterResult {
                        let uncheckedCount = missingSeries + overlapSkipped
                        let checkedCount = heldDated.count - overlapSkipped
                        let cColor = cc.isConcentrating ? DS.Palette.warningSoft : DS.Palette.textSecondary
                        let cIcon = cc.isConcentrating ? "exclamationmark.triangle.fill" : "checkmark.shield.fill"
                        let note: String = {
                            if !cc.isConcentrating && uncheckedCount > 0 {
                                return cc.note + " (among \(checkedCount) holdings with overlapping daily history — \(uncheckedCount) could not be checked)"
                            }
                            return cc.note
                        }()
                        if cc.isConcentrating || uncheckedCount == 0 {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: cIcon).font(.system(size: mvFont11)).foregroundStyle(cColor)
                                Text(note).font(.caption2).foregroundStyle(cColor).fixedSize(horizontal: false, vertical: true)
                            }
                        } else {
                            // Partial coverage — show without the green checkmark to avoid over-affirming.
                            Text(note).font(.caption2).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                // Liquidity
                if let liq = store.liquidity[idea.symbol.uppercased()] {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: liq.tier == .thin ? "drop.triangle.fill" : "drop.fill")
                            .font(.system(size: mvFont11))
                            .foregroundStyle(liq.tier == .thin ? DS.Palette.warningSoft : .secondary)
                        Text(liq.note).font(.caption2)
                            .foregroundStyle(liq.tier == .thin ? DS.Palette.warningSoft : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // Seasonality
                if let s = store.seasonality[idea.symbol.uppercased()] {
                    // UTC, matching compute()'s bucketing — a LOCAL month can disagree near a
                    // boundary and highlight the wrong bucket's stat.
                    let m = StockSageSeasonality.currentMonth()
                    if let stat = StockSageSeasonality.stat(s, month: m), stat.samples > 0 {
                        let tiltFires = StockSageExpectedValue.seasonalityTiltFires(stat)
                            && idea.advice.action != .hold && idea.advice.action != .avoid
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "calendar").font(.system(size: mvFont11)).foregroundStyle(.secondary)
                            Text(stat.note(monthName: Self.timeFormatter.monthSymbols[m - 1])
                                 + (tiltFires ? " With the seasonal tilt on, this month stat nudges this name's EV-board rank (capped ±0.03; sign flips for sell ideas)." : ""))
                                .font(.caption2)
                                .foregroundStyle(stat.isReliable ? .secondary : DS.Palette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if workspaceTypeSize.isAccessibilitySize {
                    ideaDetailFooter(idea, snapshot: snapshot)
                }

                // Bottom gap — .safeAreaInset(edge:.bottom) already insets the ScrollView
                // content on macOS 26.5, so the old 72px spacer was adding ~96px dead band.
                // A small gap is enough to visually separate content from the inset bar.
                Color.clear.frame(height: DS.Space.sm)
            }
            .padding(DS.Space.xl)
            .frame(maxWidth: 680, alignment: .leading)   // cap content for readability
            .frame(maxWidth: .infinity)                  // …centered on wide windows
            } // end VStack / ScrollView content
            // ── Pinned verdict-bearing CTA bar ──────────────────────────────
            // Floats above the scroll, always reachable. Verdict chip is CONDITIONAL:
            // only buy-family ideas have a gate; Hold/Avoid show buttons only.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !workspaceTypeSize.isAccessibilitySize {
                    ideaDetailFooter(idea, snapshot: snapshot)
                }
        } // end safeAreaInset closure
        // onChange fires when the run STARTS (Store sets backtestSymbol
        // synchronously at runBacktest entry) — scroll to the backtest anchor
        // at start so the user sees the spinner appear in place.
        .onChange(of: store.backtestSymbol) { _, sym in
            guard sym == idea.symbol else { return }
            withAnimation(.easeOut(duration: 0.35)) {
                proxy.scrollTo("backtestAnchor", anchor: .top)
            }
        }
        // Prev/next step: the sheet stays presented (item-bound, updates in place), so the
        // scroll offset would carry over to the NEW idea with the header off-screen. Snap
        // to the top instantly (no animation — reorientation, not decoration). Fires only
        // on an in-place identity change; a fresh open presents at the top anyway.
        .onChange(of: idea.id) { _, _ in
            proxy.scrollTo("sheetTopAnchor", anchor: .top)
        }
        } // end ScrollViewReader (house pattern — proxy stays in scope for .onChange)
        .modifier(DSReducedMotion())
        #if os(macOS)
        .frame(minWidth: 440, maxWidth: 680, minHeight: 480)    
        #else
        .frame(maxWidth: 680)
        #endif
        .background(
            ZStack {
                DS.Gradient.bg
                RoundedRectangle(cornerRadius: DS.Radius.modal, style: .continuous)
                    .fill(DS.Bezel.shellFill)
                RoundedRectangle(cornerRadius: DS.Radius.modal, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.modal, style: .continuous)
                .stroke(DS.Palette.surfaceStroke, lineWidth: 1)
        )
        .task(id: idea.symbol + store.derivedResearchRevision.uuidString) {
            guard !StockSageStore.isRunningTests else { return }
            guard !ProcessInfo.processInfo.arguments.contains("--qa") else { return }
            // Invalidate any prior completion mark for THIS symbol FIRST — before the debounce
            // sleep, so a revisited symbol whose earlier fetch completed without data
            // (mtfFetchCompleted already contains it, multiTimeframe[sym] == nil) shows the
            // SPINNER for the whole debounce+fetch window, never the definitive "Weekly
            // timeframe unavailable" fallback: the sheet cannot both promise "in flight"
            // (spinner) and "definitively absent" for one symbol at once. (Removing before the
            // sleep is safe: if this task is then cancelled it simply re-fetches on next open —
            // the honest behavior; a symbol with data is untouched since its render keys on
            // multiTimeframe[sym] != nil, not the mark.)
            mtfFetchCompleted.remove(idea.symbol.uppercased())
            // Rapid-stepping debounce (prev/next nav) — fires ONLY on a STEP, never on the
            // dominant plain-open path: this task re-fires for EVERY symbol the .task(id:)
            // sees, and the body below issues SIX sequential store refreshes. A step is
            // lastSheetSymbol being non-nil AND different from this symbol (first-open has
            // lastSheetSymbol == nil; re-opening the SAME symbol, e.g. a SwiftUI re-render,
            // never debounces either). Sleep ~300ms first — if the user already stepped on,
            // .task(id:) has cancelled this task (Task.sleep throws CancellationError; try?
            // swallows it and the isCancelled guard bails), so a skipped-over symbol fires
            // ZERO refreshes.
            if let last = lastSheetSymbol, last != idea.symbol {
                try? await Task.sleep(for: .milliseconds(300))
            }
            // NAV-1: closing the sheet DURING the 300ms sleep doesn't cancel this task on some
            // dismissal paths (the sheet's own onChange resets lastSheetSymbol to nil, but
            // .task(id:) cancellation isn't guaranteed to race ahead of it) — without the
            // selectedIdea != nil check, the surviving task could overwrite that nil-reset right
            // back to this symbol, leaving the debounce state pointing at a sheet that's closed.
            guard !Task.isCancelled, selectedIdea != nil else { return }
            // Record the symbol only AFTER surviving cancellation — a cancelled step must not
            // write a stale lastSheetSymbol that could mis-trigger (or skip) the next debounce.
            lastSheetSymbol = idea.symbol
            await store.refreshMultiTimeframe(symbol: idea.symbol)
            guard !Task.isCancelled else { return }
            mtfFetchCompleted.insert(idea.symbol.uppercased())
            await store.refreshPrecheck(symbol: idea.symbol)
            guard !Task.isCancelled else { return }
            await store.refreshCatalyst(symbol: idea.symbol)
            guard !Task.isCancelled else { return }
            await store.refreshSeasonality(symbol: idea.symbol)
            guard !Task.isCancelled else { return }
            await store.refreshLiquidity(symbol: idea.symbol)
            guard !Task.isCancelled else { return }
            await store.refreshTrailingStop(symbol: idea.symbol)
            // The visible Assess with AI control owns model requests.
        }
    }

    /// Step the OPEN detail sheet to the previous/next idea in board order (displayedIdeas —
    /// the same post-sort/filter order the board renders). The current index is re-resolved
    /// by id HERE, AT PRESS TIME: displayedIdeas mutates under background refresh, so an
    /// index captured at render time can be stale by the time the press lands. Unknown-id or
    /// out-of-range steps are ignored (the chevrons also disable at the ends, but a press can
    /// race a board mutation — ignoring is the safe half of the clamp). Setting selectedIdea
    /// updates the item-bound sheet IN PLACE (no dismiss) and re-fires .task(id: idea.symbol).
    private func stepSheet(_ delta: Int, from id: String) {
        // Re-check selectedIdea is still non-nil and re-resolve from ITS id, not the
        // render-time-captured `id` param: a key/chevron press can land inside the ~200-300ms
        // dismissal-window race after the user already closed the sheet (selectedIdea = nil),
        // and stepping from the stale captured id would re-present the sheet the user just
        // dismissed on a different idea.
        guard let cur = selectedIdea else { return }
        let ideas = displayedIdeas
        guard let j = SheetCandidateNavigation.neighborIndex(ids: ideas.map(\.id), currentID: cur.id, delta: delta) else { return }
        selectedIdea = ideas[j]
    }

    /// Chevron prev/next + "N of M" label for the detail-sheet header. The render-time index
    /// drives ONLY the disabled state and the label; the button ACTIONS re-resolve via
    /// stepSheet(_:from:). When the shown idea is not on the current board (opened from
    /// bestOpportunityCTA / alerts while a filter hides it, or refreshed away) both chevrons
    /// disable and NO label renders — never a fabricated position (honesty floor).
    @ViewBuilder private func sheetNavControls(_ idea: StockSageIdea) -> some View {
        let ids = displayedIdeas.map(\.id)
        HStack(spacing: 4) {
            Button { stepSheet(-1, from: idea.id) } label: {
                Image(systemName: "chevron.up").font(.system(size: mvFont12, weight: .semibold)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain).touchHitArea()
            .disabled(SheetCandidateNavigation.neighborIndex(ids: ids, currentID: idea.id, delta: -1) == nil)
            .help("Previous idea (⌥⌘↑)")
            .accessibilityLabel("Previous idea")
            // ⌥⌘-modified, not bare or ⌘-only: the sheet hosts live TextFields (journalField →
            // the sizer's Acct $/Risk % fields). Three collisions ruled out in order: (1) a bare
            // .upArrow would steal the fields' cursor-movement keys; (2) ⌘↑/⌘↓ alone would steal
            // AppKit's standard move-caret-to-start/end-of-document field-editor binding
            // (moveToBeginningOfDocument:/moveToEndOfDocument:), which fires whenever a sizer
            // field is focused; (3) ⌥⌘↑/⌥⌘↓ is not a standard field-editor or system binding
            // (checked against Apple's standard key bindings) so it is safe. House precedent:
            // X binds .cancelAction; CodeView binds ⌘-modified equivalents; this is the first
            // ⌥⌘ pair in the file.
            .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            if let label = SheetCandidateNavigation.positionLabel(ids: ids, currentID: idea.id) {
                Text(label)
                    .font(.system(size: mvFont10, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                    .accessibilityLabel("Idea \(label), board order")
                    .accessibilityIdentifier("idea.detail.position")
            }
            Button { stepSheet(+1, from: idea.id) } label: {
                Image(systemName: "chevron.down").font(.system(size: mvFont12, weight: .semibold)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain).touchHitArea()
            .disabled(SheetCandidateNavigation.neighborIndex(ids: ids, currentID: idea.id, delta: +1) == nil)
            .help("Next idea (⌥⌘↓)")
            .accessibilityLabel("Next idea")
            .keyboardShortcut(.downArrow, modifiers: [.command, .option])
        }
    }

    private func grossToNetText(prefix: String, grossLabel: String, netLabel: String, suffix: String,
                                 font: Font, color: Color) -> Text {
        let a: Text = Text(prefix).font(font).foregroundStyle(color)
        let b: Text = Text(grossLabel).font(font).foregroundStyle(color.opacity(0.7))
        let c: Text = Text(" → ").font(font).foregroundStyle(color)
        let d: Text = Text(netLabel).font(font).foregroundStyle(color)
        let e: Text = Text(suffix).font(font).foregroundStyle(color)
        // Text-in-Text interpolation preserves per-segment styling; the Text `+`
        // operator is deprecated on macOS 26.
        return Text("\(a)\(b)\(c)\(d)\(e)")
    }

    // UI wave #6: one row of the net-edge ledger — label left, value right (monospaced digits
    // so the R figures align down the column), matching this sheet's caption2/mvFont9 rhythm.
    private func ledgerRow(_ label: String, _ value: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(value).font(.system(size: mvFont11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
        }
    }

    private var financialMetricColumns: [GridItem] {
        [workspaceTypeSize.isAccessibilitySize
            ? GridItem(.flexible(), alignment: .leading)
            : GridItem(.adaptive(minimum: 130), alignment: .leading)]
    }

    private func ideaMetric(_ label: String, _ value: String, color: Color = .white,
                            sub: String? = nil, subColor: Color = DS.Palette.successSoft,
                            flash: Double? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: fontMetricLabel, weight: .medium))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let sub {
                Text(value).font(.system(size: fontMetricValue, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.75)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.18), value: flash)
                    .priceFlash(flash)
                Text(sub).font(.system(size: fontMetricLabel)).foregroundStyle(subColor)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(value).font(.system(size: fontMetricValue, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.18), value: flash)
                    .priceFlash(flash)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sub != nil ? "\(label) \(value) \(sub!)" : "\(label) \(value)")
    }

    static func signedMetricColor(positive: Bool, positiveColor: Color = DS.Palette.successSoft) -> Color {
        positive ? positiveColor : DS.Palette.dangerSoft
    }

    private func convictionMeter(_ value: Double, color: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08)).frame(height: 5)
                Capsule().fill(color)
                    .frame(width: max(4, geo.size.width * min(max(value, 0), 1)), height: 5)
            }
        }
        .frame(height: 5)
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(Int(min(max(value, 0), 1) * 100)) percent")
    }

    static func signalBlockCount(_ value: Double) -> Int {
        let v = min(max(value, 0), 1)
        return Int((v * 5).rounded())
    }

    /// Per-card staleness predicate (POST2420-COPY item 1; extended round-3 honesty hunt for
    /// `priceAsOf`): stale if EITHER the analysis is over 4h old (`generatedAt`, same threshold
    /// as `StockSageStore.ideasIsStale`, keyed on the card's own analysis time instead of the
    /// board-level `ideasUpdated` — which only advances when the WHOLE scan commits, so during a
    /// streaming scan a freshly-merged card's `generatedAt` is recent even though `ideasUpdated`
    /// hasn't moved) OR the underlying PRICE is not live/current — a cache-served idea
    /// (`partitionByCacheFreshness`/`isCacheFreshForToday`, a same-UTC-day 429-avoidance reuse
    /// left untouched by this predicate) whose price bar is not from TODAY (UTC), e.g. a
    /// weekend/offline cache hit whose last bar is days old even though `generatedAt` reads
    /// "just now". Reuses the SAME UTC-day bucketing `StockSageScanChunking.utcDayKey` already
    /// defines, so "today" means the same thing everywhere in the engine. nil `generatedAt` or
    /// nil `priceAsOf` (older/test-built ideas, mirrors the DEG-03 as-of cue's nil handling
    /// below) → that axis alone never flags stale (HONESTY_FLOOR: unknown renders nothing, never
    /// a false badge).
    static func cardIsStale(generatedAt: Date?, now: Date, priceAsOf: Date? = nil) -> Bool {
        let analysisStale: Bool = {
            guard let generatedAt else { return false }
            return now.timeIntervalSince(generatedAt) > 4 * 3600
        }()
        let priceStale: Bool = {
            guard let priceAsOf else { return false }
            guard let priceDay = StockSageScanChunking.utcDayKey(priceAsOf),
                  let currentDay = StockSageScanChunking.utcDayKey(now) else { return true }
            return priceDay != currentDay
        }()
        return analysisStale || priceStale
    }

    static func freshnessStale(asOf: Date?, now: Date) -> Bool {
        asOf.map { now.timeIntervalSince($0) > 3600 } ?? true
    }

    /// Round-H: the PRICE-only half of `cardIsStale` — same utcDayKey mismatch the detail
    /// sheet's DEG-03 "not live" cue already computes inline (~5406-5411), factored out so
    /// `bestOpportunityCard`/`bestOpportunityCTA` can reuse the identical check instead of a
    /// third hand-copied closure. Returns `priceAsOf` itself (for the label's date) when stale,
    /// nil otherwise — including when `priceAsOf` itself is nil (HONESTY_FLOOR: unknown never
    /// flags stale).
    static func staleAsOfPrice(_ priceAsOf: Date?, now: Date) -> Date? {
        guard let priceAsOf else { return nil }
        guard let priceDay = StockSageScanChunking.utcDayKey(priceAsOf),
              let currentDay = StockSageScanChunking.utcDayKey(now) else { return priceAsOf }
        return priceDay != currentDay ? priceAsOf : nil
    }

    /// Price and source are one accepted observation. Old caches/fixtures have no origin:
    /// keep that unknown, never infer Yahoo or Massive from configuration. Cache/sample
    /// remain explicit; a known provider does not imply a fresh or real-time price.
    /// The observation age shown beside a STALE verdict, dated by the MARKET clock.
    ///
    /// `StockSageSymbol.isStale` judges on `latest?.marketTime`; both render sites used
    /// `latest?.time`, the FETCH clock, so a Friday-close quote pulled two minutes ago announced
    /// itself as "last quote 2 minutes ago". One shared call so the caption can never drift from
    /// the verdict again — the same discipline `sourceTagLabel` below already uses.
    /// No `now` parameter on purpose: `.relative` formats against the current wall clock, so an
    /// injected clock would be silently ignored and read as determinism this does not have.
    nonisolated static func staleQuoteAge(_ quote: StockSageQuote?) -> String {
        quote?.marketTime.map { $0.formatted(.relative(presentation: .named)) } ?? "unknown"
    }

    static func sourceTagLabel(isSampleData: Bool, loadedFromCache: Bool, priceAsOf: Date?, now: Date,
                               priceSource: StockSagePriceSource? = nil, symbol: String? = nil) -> String? {
        if isSampleData || priceSource == .sample { return "sample" }
        let session = symbol.flatMap { priceSessionLabel(symbol: $0, at: priceAsOf, now: now,
            source: priceSource, cached: loadedFromCache) }.map { $0 + " · " } ?? ""
        let source = session + (loadedFromCache ? "cached · " : "") + (priceSource?.label ?? "source unknown")
        guard let priceAsOf else {
            return loadedFromCache || priceSource != nil ? "\(source) · time unknown" : nil
        }
        let secs = now.timeIntervalSince(priceAsOf)
        guard secs.isFinite, secs >= 0, secs < Double(Int.max) else { return "\(source) · time unverified" }
        let age: String
        if secs < 60 { age = "just now" }
        else if secs < 3600 { age = "\(Int(secs / 60))m" }
        else if secs < 86_400 { age = "\(Int(secs / 3600))h" }
        else { age = "\(Int(secs / 86_400))d" }
        return "\(source) · \(age)"
    }

    /// Date the selected observation, not just the connection. A regular close cannot become
    /// a pre/post-market price merely because the wall clock entered an extended session.
    nonisolated static func priceSessionLabel(symbol: String, at observed: Date?, now: Date,
                                             source: StockSagePriceSource?, cached: Bool) -> String? {
        guard StockSageMassive.covers(symbol), now.timeIntervalSince1970.isFinite,
              source != .sample else { return nil }
        func label(_ phase: StockSageMarketHours.Phase) -> String? {
            switch phase { case .preMarket: "Pre-market"; case .afterHours: "Post-market"; default: nil }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let current = StockSageMarketHours.nasdaqState(at: now, calendar: calendar).phase
        guard let observed, observed.timeIntervalSince1970.isFinite, observed <= now else {
            return label(current).map { $0 + " awaiting price" }
        }
        let captured = StockSageMarketHours.nasdaqState(at: observed, calendar: calendar).phase
        let matching = captured == current && calendar.isDate(observed, inSameDayAs: now)
        let quoteSource = source == .massiveSIP || source == .yahoo
        if let currentLabel = label(current) {
            guard matching, quoteSource else { return currentLabel + " awaiting price" }
            if cached { return currentLabel + " last" }
            if source == .yahoo { return currentLabel + " delayed" }
            return currentLabel + (now.timeIntervalSince(observed) <= StockSageLiveStream.maximumLiveAge ? " live" : " last")
        }
        return quoteSource ? label(captured).map { $0 + " last" } : nil
    }

    private func signalBlocks(_ value: Double, color: Color) -> some View {
        let filled = Self.signalBlockCount(value)
        return HStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(i < filled ? color : Color.white.opacity(0.10))
                    .frame(height: 6)
            }
        }
        .frame(height: 6)
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(filled) of 5 signal blocks (rules-based, not a probability)")
    }

    private func actionColor(_ a: TradeAdvice.Action) -> Color { Self.actionColorForTest(a) }

    private func actionTextColor(_ a: TradeAdvice.Action) -> Color { Self.actionTextColorForTest(a) }

    static func actionColorForTest(_ a: TradeAdvice.Action) -> Color {
        switch a {
        case .strongBuy, .buy: return DS.Palette.successSoft
        case .hold:            return DS.Palette.warningSoft
        case .avoid:           return Color.white.opacity(0.22)
        case .reduce, .sell:   return DS.Palette.dangerSoft
        }
    }

    static func actionTextColorForTest(_ a: TradeAdvice.Action) -> Color {
        switch a {
        case .avoid: return .white                     // 22%-white fill stays dark → 8.6:1
        default:     return Color(white: 0.06)         // dark ink on every pastel fill
        }
    }

    static let badgeInk = Color(white: 0.06)

    /// Fill for the "DO NOT TRADE / PROCEED WITH CAUTION / …" gate chips on the best-opportunity
    /// card and the CTA card (one seam for both — they carried the same ternary twice). dangerSoft,
    /// not danger, for the same AA reason as `actionColorForTest`; pair with `badgeInk`.
    static func gateChipColor(_ d: TradeGateVerdict.Decision) -> Color {
        d == .blocked ? DS.Palette.dangerSoft
            : (d == .caution ? DS.Palette.warningSoft.opacity(0.85) : DS.Palette.successSoft.opacity(0.85))
    }

    enum SparkTrend: String, Sendable {
        case up, down, flat, unavailable

        var summary: String {
            switch self {
            case .up: "up from first to last close"
            case .down: "down from first to last close"
            case .flat: "approximately flat from first to last close"
            case .unavailable: "trend unavailable"
            }
        }
    }

    /// Visual and spoken direction use the same existing neutral band.
    static func sparkTrend(_ spark: [Double]) -> SparkTrend {
        guard spark.count >= 2, spark.allSatisfy(\.isFinite),
              let first = spark.first, let last = spark.last, first != 0 else { return .unavailable }
        let change = (last - first) / abs(first)
        if change > 0.001 { return .up }
        if change < -0.001 { return .down }
        return .flat
    }

    static func sparkColor(_ spark: [Double]) -> Color {
        switch sparkTrend(spark) {
        case .up: DS.Palette.successSoft
        case .down: DS.Palette.danger
        case .flat, .unavailable: DS.Palette.textSecondary
        }
    }

    @ViewBuilder
    private func tradePlanOverlay(_ idea: StockSageIdea, domain: (lo: Double, hi: Double)?) -> some View {
        if let stop = idea.advice.stopPrice, let target = idea.advice.targetPrice,
           !idea.spark.isEmpty,
           let domain {
            let entry = idea.price
            let stopY = 1 - SparkSeries.fraction(stop, in: domain)     // Sparkline draws 0→bottom, 1→top
            let targetY = 1 - SparkSeries.fraction(target, in: domain)
            let entryY = 1 - SparkSeries.fraction(entry, in: domain)
            GeometryReader { geo in
                let h = geo.size.height
                let w = geo.size.width
                ZStack(alignment: .topLeading) {
                    // Translucent bands: entry→stop (danger) and entry→target (success).
                    // Built from the actual Y values, not a long/short assumption — for a
                    // sell-family idea stop > entry in price terms so stopY < entryY on
                    // screen, and the band still spans exactly entry↔stop either way.
                    Rectangle()
                        .fill(DS.Palette.danger.opacity(0.08))
                        .frame(width: w, height: abs(stopY - entryY) * h)
                        .offset(y: min(stopY, entryY) * h)
                    Rectangle()
                        .fill(DS.Palette.success.opacity(0.08))
                        .frame(width: w, height: abs(targetY - entryY) * h)
                        .offset(y: min(targetY, entryY) * h)

                    let labelH = tradePlanLabelHeight
                    let stopLabelY = SparkSeries.clampedLabelY(stopY * h, height: h, labelHeight: labelH)
                    let targetLabelY = SparkSeries.clampedLabelY(targetY * h, height: h, labelHeight: labelH)
                    let (stopFinalY, targetFinalY) = SparkSeries.deconflictedLabelYs(stopLabelY, targetLabelY, labelHeight: labelH, height: h)
                    tradePlanLine(y: stopY * h, labelY: stopFinalY, width: w, color: DS.Palette.dangerSoft, label: "Stop \(adaptivePrice(stop))")
                    tradePlanLine(y: targetY * h, labelY: targetFinalY, width: w, color: DS.Palette.successSoft, label: "Target \(adaptivePrice(target))")

                    // Last-bar marker: the price the plan was computed against.
                    // L4 dedup (critique fleet #1): this whole overlay is .accessibilityHidden +
                    // .allowsHitTesting(false) below, so a .help/.accessibilityLabel here was dead
                    // (never hit-testable, never VoiceOver-reachable) — deleted. Coverage moved to
                    // the Sparkline container's .help (the hit-testable parent).
                    Circle()
                        .fill(DS.Palette.accent)
                        .frame(width: 6, height: 6)
                        .position(x: w, y: entryY * h)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)   // the sparkline's own accessibilityLabel above already covers high/low/trend
        }
    }

    /// One dashed stop/target line at `y` + its trailing price label at `labelY` (may differ
    /// from `y` when clamped/de-collided — see `clampedLabelY`/`deconflictedLabelYs`) within a
    /// `width`-wide overlay. Shared by tradePlanOverlay's stop and target lines.
    private func tradePlanLine(y: CGFloat, labelY: CGFloat, width: CGFloat, color: Color, label: String) -> some View {
        // .topLeading (not .leading) makes the Text's natural position top-left (top at y=0),
        // matching the semantics clampedLabelY/deconflictedLabelYs assume: labelY is the label's
        // vertical CENTER, so top = labelY - labelH/2. The Path is a greedy fill either way.
        // Sanity: h=64, lh=13 (mvFont9=9+4) — bottom case labelY=57.5 → top=51, bottom=64 (fits);
        // top case labelY=6.5 → top=0, bottom=13 (fits).
        ZStack(alignment: .topLeading) {
            Path { p in
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: width, y: y))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            Text(label)
                .font(.system(size: mvFont9, weight: .semibold))
                .foregroundStyle(color)
                .padding(.horizontal, 3).padding(.vertical, 1)
                .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 2))
                .offset(x: 2, y: labelY - tradePlanLabelHeight / 2)
        }
    }

    /// Approximate rendered height of a trade-plan label chip (font + vertical padding),
    /// scaling with Dynamic Type via `mvFont9` so the clamp keeps tracking real text size.
    private var tradePlanLabelHeight: CGFloat { mvFont9 + 4 }

    // MARK: Empty

    private var emptyState: some View {
        VStack(spacing: DS.Space.sm) {
            ZStack {
                if reduceMotion {
                    // Reduce Motion: static halo (no breathing loop).
                    Circle()
                        .fill(DS.Palette.accent.opacity(0.14))
                        .frame(width: 52, height: 52)
                        .blur(radius: 14)
                        .allowsHitTesting(false)
                } else {
                    PhaseAnimator([0.10, 0.18, 0.10]) { opacity in
                        Circle()
                            .fill(DS.Palette.accent.opacity(opacity))
                            .frame(width: 52, height: 52)
                            .blur(radius: 14)
                            .allowsHitTesting(false)
                    } animation: { opacity in
                        opacity > 0.14
                            ? .spring(duration: 2.2, bounce: 0.06)
                            : .easeOut(duration: 1.8)
                    }
                }
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: mvFont22, weight: .light))
                    .foregroundStyle(DS.Palette.accentText)
                    .frame(width: 50, height: 50)
                    .background(RadialGradient(colors: [DS.Palette.accent.opacity(0.18), DS.Palette.accent.opacity(0.05)],
                                               center: .center, startRadius: 0, endRadius: 25), in: Circle())
                    .overlay(Circle().stroke(LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.04)],
                                                            startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .shadow(color: DS.Palette.accent.opacity(0.26), radius: 14, y: 3)
            }
            Text("No symbols tracked yet.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 28)
    }
}

/// Sections shown inside the single Markets tab.
enum MarketSection: String, CaseIterable, Identifiable {
    case watchlist, ideas, catalysts, all, heatmap, portfolio, alerts, chat, briefing, research, paper
    case sameDay, weekResearch, fortnightResearch, library, microcap, screener, largecap
    var id: String { rawValue }
    static let phoneSections: [Self] = [.sameDay, .weekResearch, .fortnightResearch, .library]
    static let recordSections: [Self] = [.briefing, .watchlist, .portfolio, .chat, .alerts]
    static let contextSections: [Self] = [.all, .catalysts, .heatmap, .ideas, .paper]
    var primaryDestination: Self {
        #if os(macOS)
        StockSageDesktop.sections.contains(self) ? self : .library
        #else
        Self.phoneSections.contains(self) ? self : .library
        #endif
    }
    var libraryPath: [Self] { primaryDestination == .library && self != .library ? [self] : [] }
    var researchHorizon: StockSageHorizonResearch.Horizon? {
        switch self {
        case .weekResearch: .week
        case .fortnightResearch: .fortnight
        default: nil
        }
    }
    static func researchDestination(_ horizon: StockSageHorizonResearch.Horizon) -> Self {
        horizon == .week ? .weekResearch : .fortnightResearch
    }
    func resolved(legacyHorizon: StockSageHorizonResearch.Horizon) -> Self {
        self == .research ? Self.researchDestination(legacyHorizon) : self
    }
    var tabTitle: String {
        switch self {
        case .weekResearch: "1–7 days"
        case .fortnightResearch: "7–14 days"
        default: workspaceTitle
        }
    }
    var workspaceTitle: String {
        switch self {
        case .briefing: "Saved research"
        case .all: "Markets"
        case .ideas: "Rules screener"
        case .portfolio: "Holdings & journal"
        case .catalysts: "Events & model setup"
        default: title
        }
    }

    var title: String {
        switch self {
        case .watchlist: return "Watchlist"
        case .ideas:     return "Ideas"
        case .catalysts: return "Catalysts"
        case .all:       return "All"
        case .heatmap:   return "Heatmap"
        case .portfolio: return "Portfolio"
        case .alerts:    return "Alerts"
        case .briefing:  return "Briefing"
        case .chat:      return "Chat"
        case .research:  return "Research"
        case .paper:     return "Legacy paper history"
        case .microcap: return "Micro cap"
        case .largecap: return "Large cap"
        case .screener: return "Stock screener"
        case .sameDay: return "Same-day pick"
        case .weekResearch: return "1–7 trading days"
        case .fortnightResearch: return "7–14 trading days"
        case .library: return "Library"
        }
    }

    /// SF Symbol for the iPhone tab bar; the Mac sidebar maps most routes to outline glyphs.
    var icon: String {
        switch self {
        case .watchlist: return "star.fill"
        case .ideas:     return "lightbulb.fill"
        case .catalysts: return "calendar.badge.clock"
        case .all:       return "chart.bar.fill"
        case .heatmap:   return "square.grid.3x3.fill"
        case .portfolio: return "briefcase.fill"
        case .alerts:    return "bell.fill"
        case .briefing:  return "doc.text.fill"
        case .chat:      return "bubble.left.and.bubble.right.fill"
        case .research:  return "doc.text.magnifyingglass"
        case .paper:     return "arrow.left.arrow.right"
        case .microcap: return "waveform.path"
        case .largecap: return "building.2"
        case .screener: return "line.3.horizontal.decrease.circle"
        case .sameDay: return "sun.max"
        case .weekResearch: return "chart.xyaxis.line"
        case .fortnightResearch: return "calendar"
        case .library: return "books.vertical"
        }
    }

}

/// Watchlist ordering (Chat C feature). `apply` is pure → unit-tested.
enum MarketSort: String, CaseIterable, Identifiable {
    case feed, change, signal, symbol
    var id: String { rawValue }
    var title: String {
        switch self {
        case .feed:   return "Default"
        case .change: return "Top gainers"
        case .signal: return "Strongest signal"
        case .symbol: return "A–Z"
        }
    }
    /// Rank for the "strongest signal" sort: strong > buy/sell > hold.
    static func rank(_ r: StockSageRecommendation) -> Int {
        switch r {
        case .strongBuy, .strongSell: return 2
        case .buy, .sell:             return 1
        case .hold:                   return 0
        }
    }
    func apply(_ syms: [StockSageSymbol]) -> [StockSageSymbol] {
        switch self {
        case .feed:   return syms
        case .symbol: return syms.sorted { $0.symbol.localizedCaseInsensitiveCompare($1.symbol) == .orderedAscending }
        case .change: return syms.sorted { ($0.sessionChangePercent ?? -.infinity) > ($1.sessionChangePercent ?? -.infinity) }
        case .signal:
            return syms.sorted { a, b in
                let ra = StockSageSignalEngine.generateSignal(for: a).map { MarketSort.rank($0.recommendation) } ?? -1
                let rb = StockSageSignalEngine.generateSignal(for: b).map { MarketSort.rank($0.recommendation) } ?? -1
                if ra != rb { return ra > rb }
                return (a.sessionChangePercent.map { abs($0) } ?? -.infinity) > (b.sessionChangePercent.map { abs($0) } ?? -.infinity)
            }
        }
    }
}



struct BestOpportunityActionCard: View {
    let symbol: String
    let actionLabel: String
    let actionColor: Color
    let actionTextColor: Color
    let isCrypto: Bool
    let entryText: String        // "Entry ~184.20"
    let stopText: String?        // "stop 178.50"
    let sizeText: String         // sized line OR "Set account to size…"
    let sizeIsWarning: Bool      // true when the sized notional exceeds the account
    let evText: String            
    var gateLabel: String? = nil
    var gateColor: Color = .clear
    let caveatText: String       // MoneyVelocityCopy.bestOpportunity — the honesty tail
    let varianceText: String?    // crypto-only 24h range line; nil for equities
    /// Round-H: non-nil ⇒ entry/stop/size above are off a stale (prior-UTC-day) cache price —
    /// pre-formatted "⚠︎ Price as of … — not live; re-price before ordering." line, or nil when
    /// the price is live/unknown (HONESTY_FLOOR: unknown never flags stale). Defaulted nil so
    /// any other construction site stays valid without threading it through.
    var staleAsOfText: String? = nil
    let accessibilityText: String
    let onTap: () -> Void
    let onCopy: () -> Void
    var mvFont9: CGFloat = 9
    var mvFont10: CGFloat = 10
    var mvFont11: CGFloat = 11
    var mvFont12: CGFloat = 12
    var mvFont13: CGFloat = 13
    var mvFont15: CGFloat = 15

    private var tint: Color { isCrypto ? DS.Palette.warningSoft : DS.Palette.accent }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onTap) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: DS.Space.sm) {
                        Image(systemName: "bolt.fill").font(.system(size: mvFont12)).foregroundStyle(tint)
                        Text("Do this now").font(.system(size: mvFont11, weight: .bold)).foregroundStyle(.white)
                        Spacer()
                        Text(symbol).font(.system(size: mvFont15, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        Text(actionLabel).font(.system(size: mvFont10, weight: .bold))
                            .foregroundStyle(actionTextColor)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(actionColor, in: Capsule())
                        if let gateLabel {
                            Text(gateLabel).font(.system(size: mvFont9, weight: .bold))
                                .foregroundStyle(MarketsView.badgeInk)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(gateColor, in: Capsule())
                                .lineLimit(1).fixedSize()
                        }
                    }
                    HStack(spacing: DS.Space.sm) {
                        Text(entryText).font(.system(size: mvFont13, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                        if let stopText {
                            Text(stopText).font(.system(size: mvFont13, weight: .semibold, design: .rounded)).foregroundStyle(DS.Palette.dangerSoft)
                        }
                        Spacer(minLength: 0)
                    }
                    // Round-H: entryText/sizeText above are a placeable order — flag it when
                    // off a stale (prior-UTC-day) cache price, same wording as the detail sheet.
                    if let staleAsOfText {
                        Text(staleAsOfText)
                            .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(sizeText)
                        .font(.system(size: mvFont9, weight: .medium))
                        .foregroundStyle(sizeIsWarning ? DS.Palette.warningSoft : DS.Palette.successSoft)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Text(evText).font(.system(size: mvFont12, weight: .bold)).foregroundStyle(DS.Palette.successSoft)
                        Text(caveatText).font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if let varianceText {
                        Text(varianceText)
                            .font(.system(size: mvFont9, weight: .medium))
                            .foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
                .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(tint.opacity(0.35), lineWidth: 1))
            }
            .buttonStyle(LuxPressStyle())
            .accessibilityLabel(accessibilityText)
            HStack(spacing: 6) {
                Spacer()
                Button(action: onCopy) {
                    Label("Copy today's plan", systemImage: "checklist").font(.system(size: mvFont9, weight: .medium))
                }
                .buttonStyle(.plain).foregroundStyle(DS.Palette.accentText)
                .help("Copy a checklist — best bet, the pre-trade gate verdict, and the size — to the clipboard. Estimates, not advice.")
            }
        }
    }
}


// Concrete improvement: EV badge in ideaCard now has accessibilityLabel (a11y gap fixed, DS tokens used, no hardcoded colors) - line ~2610


enum BacktestVerdict {
    static func metricColor(positive: Bool, significant: Bool) -> Color {
        guard significant else { return DS.Palette.textSecondary }
        // dangerSoft, not danger: every caller renders this at ~12.5pt (ideaMetric's value
        // Text) — the wave's own small-danger-TEXT-is-AA invariant applies here too.
        return positive ? DS.Palette.successSoft : DS.Palette.dangerSoft
    }
}

// MARK: - Detail-sheet prev/next candidate navigation (pure index math)

enum SheetCandidateNavigation {
    /// 0-based index of the neighbor `delta` steps from `currentID` in `ids`, or nil
    /// (unknown id / out of range).
    static func neighborIndex(ids: [String], currentID: String, delta: Int) -> Int? {
        guard let i = ids.firstIndex(of: currentID) else { return nil }
        let j = i + delta
        return ids.indices.contains(j) ? j : nil
    }

    /// 1-based "N of M" position label, or nil when `currentID` is not on the board —
    /// honesty floor: never fabricate a position for an idea the board no longer shows.
    static func positionLabel(ids: [String], currentID: String) -> String? {
        guard let i = ids.firstIndex(of: currentID) else { return nil }
        return "\(i + 1) of \(ids.count)"
    }
}
