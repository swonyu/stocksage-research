import Foundation

/// The research app starts without a provider. A web preference and model access
/// are separate choices. Test sessions must install an in-memory URL protocol.
nonisolated enum StockSageResearchAccess {
    static var webEnabled: Bool {
        !StockSageStore.isRunningTests && ToolPolicy.isExternalAllowed
    }

    static var modelsEnabled: Bool {
        !StockSageStore.isRunningTests &&
            ProcessInfo.processInfo.environment["STOCKSAGE_RESEARCH_ENABLE_MODELS"] == "1"
    }

    private static func isFixture(_ session: URLSession) -> Bool {
        guard StockSageStore.isRunningTests,
              let protocols = session.configuration.protocolClasses,
              protocols.count == 1, let type = protocols.first else { return false }
        return String(reflecting: type).hasPrefix("StockSageTests.")
    }

    static func allows(session: URLSession, request: URLRequest) -> Bool {
        guard let url = request.url else { return false }
        if StockSageStore.isRunningTests { return isFixture(session) }
        if StockSageLocalModelServer.isLoopback(url) { return modelsEnabled }
        return webEnabled
    }

    static func modelData(for request: URLRequest, session: URLSession,
                          maximumBytes: Int) async throws -> (Data, URLResponse) {
        guard modelsEnabled || isFixture(session) else { throw URLError(.notConnectedToInternet) }
        return try await StockSageHTTP.data(for: request, session: session, maximumBytes: maximumBytes)
    }
}

/// Stable identifiers for data this app stores locally.
nonisolated enum StockSageRecordKeys {
    static let journal = "stocksage.journal.v1"
    static let calibration = "stocksage.calibration.v1"
}

extension StockSageResearchAccess {
    /// Let a test runner place disposable files in its isolated directory.
    /// Production code always uses the platform's temporary directory.
    static var scratchDirectory: URL {
        if StockSageStore.isRunningTests,
           let path = ProcessInfo.processInfo.environment["TMPDIR"],
           path.hasPrefix("/"), path != "/" {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.temporaryDirectory
    }
}
