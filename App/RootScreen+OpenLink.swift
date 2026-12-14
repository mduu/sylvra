import AppKit
import FeatureInbox
import SwiftUI
import SylvraCore

/// Pull requests opened from outside Sylvra: `open -a Sylvra https://github.com/owner/repo/pull/12`, or another app
/// opening the link with Sylvra (Mina's *Review in Sylvra*). The pull request opens as if picked in the inbox, also
/// when the inbox does not list it; one GitHub doesn't find is reported in the inbox.
extension RootScreen {
    func openPullRequest(link url: URL) {
        let inbox = environment.inbox
        Task {
            guard let id = await inbox.pullRequest(openedFrom: url) else { return }
            NSApplication.shared.activate()
            showPullRequest(id)
        }
    }
}
