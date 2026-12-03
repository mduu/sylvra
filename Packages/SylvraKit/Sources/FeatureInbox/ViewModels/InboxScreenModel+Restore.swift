import Foundation
import SylvraCore

/// The selected pull request across launches.
extension InboxScreenModel {
    /// Stores the selected pull request for the next launch; a selection made by the reviewer replaces the one
    /// still waiting to be restored.
    public func rememberSelection(_ id: PullRequestID?) {
        if id != nil { restoredSelection = nil }
        if let id, let data = try? JSONEncoder().encode(id) {
            defaults?.set(data, forKey: Self.selectionKey)
        } else {
            defaults?.removeObject(forKey: Self.selectionKey)
        }
    }

    /// The pull request to select again once a list shows it; gives up when the inbox and the browsed repository
    /// have loaded without it (merged long ago, or no longer visible).
    public func takeRestoredSelection() -> PullRequestID? {
        guard let id = restoredSelection else { return nil }
        if summary(for: id) != nil {
            restoredSelection = nil
            return id
        }
        let browserDone = browser.map { $0.loadState != .loading } ?? true
        if hasRefreshed, browserDone { restoredSelection = nil }
        return nil
    }
}
