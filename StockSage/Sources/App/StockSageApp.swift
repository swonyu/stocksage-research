import SwiftUI
import UserNotifications
#if os(macOS)
import AppKit

@MainActor final class StockSageQuitDelegate: NSObject, NSApplicationDelegate {
    private var quitting = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard StockSageResearchAccess.modelsEnabled else { return }
        StockSageLocalModelStartup.shared.startFromSavedSettings()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !StockSageStore.isRunningTests else { return .terminateNow }
        guard !quitting else { return .terminateLater }
        StockSageMicrocapMonitor.shared.stop()
        StockSageMicrocapMonitor.largecap.stop()
        let codexCleanup = StockSageCodexResearch.beginShutdown()
        let config = StockSageResearchAccess.modelsEnabled ? StockSageLocalModelStartup.shared.quitConfig(defaults: .standard) : nil
        quitting = true
        Task {
            guard await codexCleanup.value else {
                let alert = NSAlert()
                alert.messageText = "Research process could not be stopped"
                alert.informativeText = "StockSage is staying open because an owned research process is still running. Try quitting again."
                alert.addButton(withTitle: "Keep StockSage Open")
                alert.runModal()
                StockSageCodexResearch.cancelShutdown(); quitting = false
                sender.reply(toApplicationShouldTerminate: false)
                return
            }
            guard let config else {
                sender.reply(toApplicationShouldTerminate: true)
                return
            }
            let wasBusy = await StockSageLocalModelServer.beginShutdown()
            let unloaded: Bool
            if config.supportsLocalUnload {
                unloaded = await StockSageLocalModelServer.unloadOnQuit(config, inferenceWasActive: wasBusy)
            }
            else { unloaded = true }
            var shouldQuit = true
            if !unloaded {
                let alert = NSAlert()
                alert.messageText = "Model unload could not be confirmed"
                alert.informativeText = "StockSage stopped sending AI requests, but the model server did not confirm unloading. You can unload it in LM Studio or Ollama. Model files and your records are kept."
                alert.addButton(withTitle: "Quit Anyway")
                alert.addButton(withTitle: "Keep StockSage Open")
                shouldQuit = alert.runModal() == .alertFirstButtonReturn
            }
            if !shouldQuit {
                StockSageCodexResearch.cancelShutdown()
                StockSageLocalModelServer.cancelShutdown(); quitting = false
            }
            sender.reply(toApplicationShouldTerminate: shouldQuit)
        }
        return .terminateLater
    }
}
#endif

/// Reject the retired capture flag before SwiftUI constructs any preference-backed
/// App properties, scenes or shared stores. Component fixtures run in the test host.
@main
enum StockSageLauncher {
    static let unsupportedQAMessage = "The former --qa capture mode is unavailable. Use isolated component fixture tests; full-app QA is not configured.\n"

    @MainActor static func main() {
        if CommandLine.arguments.contains("--qa") {
            FileHandle.standardError.write(Data(unsupportedQAMessage.utf8))
            exit(64)
        }
        StockSageApp.main()
    }
}

struct StockSageApp: App {
    @StateObject private var chatSession = StockSageChatSession(
        historyURL: StockSageStore.isRunningTests ? nil : StockSageChatSession.localHistoryURL)
    #if os(macOS)
    @NSApplicationDelegateAdaptor(StockSageQuitDelegate.self) private var quitDelegate
    @AppStorage("stocksage.monitor.autostart") private var monitorAutostart = false
    #endif
    @AppStorage("stocksage.onboarding.done") private var onboardingDone = false
    @State private var showOnboarding = false
    @Environment(\.scenePhase) private var scenePhase
    
    init() {
        guard !StockSageStore.isRunningTests else { return }
        // Readback precedes legacy deletion. Settings surfaces any Keychain failure and
        // permits retry; a failed migration must not destroy a working credential.
        StockSageModelIdentityMigration.migrate(defaults: .standard)
        #if os(iOS)
        // Set delegate BEFORE the app finishes launching so foreground banners work
        UNUserNotificationCenter.current().delegate = StockSageNotificationDelegate.shared
        StockSageNotificationHandler.shared.startObservingResearch()
        // MetricKit field telemetry (external-report item 10) — local-only, nothing transmitted.
        StockSageTelemetry.shared.start()
        #endif
    }

    var body: some Scene {
        WindowGroup(StockSageStore.isRunningTests ? "StockSage — Automated Tests" : "StockSage", id: "main") {
            if !StockSageStore.isRunningTests {
                Group { MarketsView(chatSession: chatSession) }
                    .tint(DS.Palette.accent)
                    #if os(macOS)
                    .frame(minWidth: 900, minHeight: 700)   // mac window floor — on iOS this forced
                                                            // a 900pt canvas onto a 430pt phone (clip)
                    #endif
                    .preferredColorScheme(.dark)
                    #if os(macOS)
                    .safeAreaInset(edge: .bottom) {
                        let startup = StockSageLocalModelStartup.shared
                        if !startup.ready, let message = startup.message {
                            HStack {
                                if startup.isWorking { ProgressView().controlSize(.small) }
                                Text(message).font(.callout).textSelection(.enabled)
                                Spacer()
                                if !startup.isWorking {
                                    Button("Retry model") { Task { await startup.retryFromSavedSettings() } }
                                }
                            }
                            .padding().background(.bar)
                        }
                    }
                    #endif
                    .sheet(isPresented: $showOnboarding) {
                        OnboardingSheet(isPresented: $showOnboarding)
                    }
                    .task {
                        if !onboardingDone { showOnboarding = true }
                        #if os(macOS)
                        // Autostart is a Settings opt-in (default OFF): the monitor's own honesty
                        // gates (no sample/cached/stale pushes) still apply to every cycle.
                        if monitorAutostart { try? StockSageMonitor.shared.start() }
                        #endif
                    }
                    // Settings' "Show the welcome checklist again" flips onboardingDone to
                    // false — re-present live (the .task above runs once per window; without
                    // this the reopen would silently wait for the next launch).
                    .onChange(of: onboardingDone) {
                        if !onboardingDone { showOnboarding = true }
                    }
                    #if os(iOS)
                    // One lifecycle entry for launch AND return: respect the saved iOS opt-out.
                    // No start after awaiting permission (the app could have backgrounded or
                    // been opted out meanwhile). start() owns the single permission request.
                    .onChange(of: scenePhase, initial: true) {
                        switch scenePhase {
                        case .active:
                            StockSageMonitor.shared.resumeForegroundMonitoring()
                            StockSageMonitor.shared.clearBadge()   // alerts read on return — badge honest again
                        case .background:
                            StockSageMonitor.shared.stop() // pause; retain the user's choice
                            StockSageNotificationHandler.shared.stopAudio()
                        default: break
                        }
                    }
                    #endif
            } else {
                Text("Automated test host. App startup services are disabled.")
                    .padding()
            }
        }
        #if os(macOS)
        .defaultLaunchBehavior(StockSageStore.isRunningTests ? .suppressed : .automatic)
        .restorationBehavior(StockSageStore.isRunningTests ? .disabled : .automatic)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1280, height: 840)
        .windowToolbarStyle(.unifiedCompact)
        #endif


        #if os(macOS)
        Settings {
            StockSageSettingsView()
                .tint(DS.Palette.accent)
                // Same dark commitment as the main window: the Form's DS.Palette
                // captions (white-opacity) were unreadable on a light system Form.
                .preferredColorScheme(.dark)
        }
        #endif
    }
}
