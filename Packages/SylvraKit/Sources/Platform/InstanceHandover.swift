import Foundation

/// What a launch does when another Sylvra already runs (pure; see `InstanceLock`).
public enum InstanceHandover {
    /// Where a link this copy receives goes.
    public enum LinkRoute: Equatable, Sendable {
        /// Opened with the running copy's bundle: Launch Services hands it to that process.
        case runningCopy
        /// The running Sylvra is this very bundle (`open -n`): Launch Services can't tell the two apart, so the
        /// link is dropped and the running one only brought forward. An Apple Event to its process would need the
        /// Automation permission.
        case dropped
    }

    public static func route(runningBundle: URL, ownBundle: URL) -> LinkRoute {
        runningBundle.standardizedFileURL == ownBundle.standardizedFileURL ? .dropped : .runningCopy
    }
}
