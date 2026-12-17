import Combine
import Foundation
import SwiftUI

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults: UserDefaults

    @Published var webAccess: Bool {
        didSet {
            defaults.set(webAccess, forKey: Keys.webAccess)
            if webAccess != oldValue {
                defaults.set(UUID().uuidString, forKey: Keys.policyRevision)
            }
        }
    }
    /// Offline Mode — the stronger constraint: with it ON, no network is attempted at all.
    @Published var offlineOnly: Bool {
        didSet {
            defaults.set(offlineOnly, forKey: Keys.offlineOnly)
            if offlineOnly != oldValue {
                defaults.set(UUID().uuidString, forKey: Keys.policyRevision)
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        webAccess = AppSettings.webAccessValue(Keys.webAccess, defaults: defaults)
        offlineOnly = defaults.bool(forKey: Keys.offlineOnly)
    }

    enum Keys {
        nonisolated static let webAccess = "set_webAccess"
        nonisolated static let offlineOnly = "set_offlineOnly"
        nonisolated static let policyRevision = "set_policyRevision"
    }

    // MARK: - Nonisolated, actor-safe accessors (used by ToolPolicy from off-main contexts)

    /// Read a Bool that DEFAULTS TO TRUE when the key has never been written.
    nonisolated static func webAccessValue(_ key: String, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: key)
    }

    /// Opaque identity for native policy edits; reading or loading settings does not create one.
    nonisolated static func policyRevision(defaults: UserDefaults = .standard) -> String? {
        defaults.string(forKey: Keys.policyRevision)
    }

    /// True when Offline Mode is on (defaults OFF).
    nonisolated static var isOfflineOnly: Bool { UserDefaults.standard.bool(forKey: Keys.offlineOnly) }
}
