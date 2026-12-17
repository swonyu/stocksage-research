import Foundation
import Testing
@testable import StockSage

@Suite(.serialized)
@MainActor
struct StockSageResearchAccessTests {
    @Test func freshPreferencesStartWithoutWebAccess() throws {
        let suite = "org.example.StockSageResearch.tests." + UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: preferences)
        #expect(!settings.webAccess)
        #expect(preferences.object(forKey: AppSettings.Keys.webAccess) == nil)
        settings.webAccess = true
        #expect(AppSettings(defaults: preferences).webAccess)
        settings.webAccess = false
        #expect(!AppSettings(defaults: preferences).webAccess)
    }

    @Test func testHostCannotOpenNativeTransports() throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        #expect(!StockSageResearchAccess.webEnabled)
        #expect(!StockSageResearchAccess.modelsEnabled)
        for location in ["https://example.invalid/quotes", "http://127.0.0.1:1234/v1/models"] {
            let url = try #require(URL(string: location))
            #expect(!StockSageResearchAccess.allows(session: session, request: URLRequest(url: url)))
        }
    }

    @Test func noStoredKeychainAccessInTestHost() throws {
        try #require(StockSageStore.isRunningTests)
        let storage = StockSageMassiveCredential.keychain
        #expect(try storage.read() == nil)
        #expect(throws: (any Error).self) { try storage.write("fixture") }
    }

    @Test func missingContactStopsNativeFilingRequest() async throws {
        let url = try #require(URL(string: "https://example.invalid/synthetic.json"))
        do {
            _ = try await StockSageDisclosureService.transport(URLRequest(url: url))
            Issue.record("Missing SEC contact should prevent use of the native transport.")
        } catch let error as URLError {
            #expect(error.code == .userAuthenticationRequired)
        }
    }
}
