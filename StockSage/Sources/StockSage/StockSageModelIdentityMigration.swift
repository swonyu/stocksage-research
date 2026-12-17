import Foundation

enum StockSageModelIdentityMigration {
    static let markerKey = "stocksage.modelSettings.migratedTo"
    static let inProgress = "gemma-4-31b-qat.v1.inProgress"
    static let done = "gemma-4-31b-qat.v1"

    static func migrate(defaults: UserDefaults) {
        typealias S = StockSageLocalModelServer
        guard defaults.string(forKey: markerKey) != done else { return }
        guard let savedModel = defaults.string(forKey: S.modelKey) else {
            // A fresh install has no saved model at all; it gets the new default constant and
            // must never be marked unmigrated.
            defaults.set(done, forKey: markerKey)
            return
        }
        let trimmed = savedModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.hasSuffix(":latest") ? String(trimmed.dropLast(":latest".count)) : trimmed
        let savedURL = defaults.string(forKey: S.urlKey) ?? ""
        // A custom Gemma endpoint is an intentional supported choice unless this migration
        // recorded that it started. The model/URL pair alone is not interruption evidence.
        let isHalfMigrated = defaults.string(forKey: markerKey) == inProgress
            && stripped == S.gemmaModel && !isManagedGemmaEndpoint(savedURL)
        guard S.retiredManagedIdentities.contains(stripped) || isHalfMigrated else {
            // Not a retired identity and not a half-migrated one: a deliberate choice (including
            // an already-correct Gemma setting) is never overridden.
            defaults.set(done, forKey: markerKey)
            return
        }
        defaults.set(inProgress, forKey: markerKey)
        let destinationURL = isManagedGemmaEndpoint(savedURL) ? savedURL : S.lmStudioURL
        // Model first, then URL: URL-first would transiently produce the retired model paired
        // with the new URL, which is a worse intermediate state than the one being migrated away
        // from. Because the destination is a pure function of the ORIGINAL saved pair (read
        // above, not re-read here), re-running this after a crash between these two writes always
        // recomputes the same destination and completes correctly.
        S.setSetting(S.gemmaModel, for: S.modelKey, defaults: defaults)
        S.setSetting(destinationURL, for: S.urlKey, defaults: defaults)
        defaults.set(done, forKey: markerKey)
    }

    private static func isManagedGemmaEndpoint(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString) else { return false }
        return StockSageLocalModelServer.isLoopback(url) && url.port.map { [1234, 18080].contains($0) } == true
    }
}
