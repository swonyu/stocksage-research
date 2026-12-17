import SwiftUI
import UserNotifications
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif


enum PlatformClipboard {
    @MainActor static func copy(_ string: String) {
        #if canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #else
        UIPasteboard.general.string = string
        #endif
    }
}


extension View {
    @ViewBuilder func touchHitArea() -> some View {
        #if os(iOS)
        self.padding(12).contentShape(Rectangle()).padding(-12)
        #else
        self
        #endif
    }

    @ViewBuilder func decimalKeyboardOnIOS(_ numeric: Bool = true) -> some View {
        #if os(iOS)
        if numeric { self.keyboardType(.decimalPad).autocorrectionDisabled() } else { self }
        #else
        self
        #endif
    }

    /// `.help` on every platform, plus a visible ⓘ on iOS. Use for caveats a sighted
    /// phone user must be able to reach; plain `.help` stays fine for pure hover polish.
    @ViewBuilder func explain(_ text: String) -> some View {
        #if os(iOS)
        self.help(text).modifier(ExplainAffordance(text: text))
        #else
        self.help(text)
        #endif
    }
}

#if os(iOS)
struct ExplainAffordance: ViewModifier {
    let text: String
    @State private var showing = false
    func body(content: Content) -> some View {
        HStack(spacing: 3) {
            content
            Button { showing = true } label: {
                Image(systemName: "info.circle")
                    .font(.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .buttonStyle(.plain)
            .touchHitArea()
            .accessibilityHidden(true)   // the .help already speaks this
        }
        .popover(isPresented: $showing) {
            ScrollView {
                Text(text)
                    .font(.body)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(DS.Space.md)
            }
            .frame(maxWidth: 320)
            .presentationCompactAdaptation(.popover)
            .presentationBackground(DS.Palette.bgTop)
        }
    }
}
#endif

#if os(iOS)
/// iOS suppresses notification banners while the app is FOREGROUND unless a delegate
/// opts in — and foreground is exactly when the iOS monitor runs (no background daemon).
/// Without this, every alert the monitor pushes on-phone would be silently invisible.
final class StockSageNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = StockSageNotificationDelegate()
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        await StockSageNotificationHandler.shared.present(notification.request.content)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        await MainActor.run {
            StockSageNotificationRouter.shared.receive(action: response.actionIdentifier,
                userInfo: response.notification.request.content.userInfo)
        }
    }
}

#endif

// Cross-platform constant (the POSTER is iOS-only, but the MarketsView listener compiles
// on both platforms — macOS simply never receives it).
extension Notification.Name {
    /// Payload: the tapped alert's symbol (String) in `object`.
    static let stockSageOpenSymbol = Notification.Name("stocksage.openSymbol")
    static let stockSageResearchReady = Notification.Name("stocksage.researchReady")
}
