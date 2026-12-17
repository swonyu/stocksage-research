import Foundation

enum TomFlagTestLock {
    // NSLock is already Sendable, so a plain `static let` suffices.
    static let lock = NSLock()
}
