import AppKit
import FeatureInbox
import SwiftUI
import SylvraCore

/// Pull requests opened from outside Sylvra: `open -a Sylvra https://github.com/owner/repo/pull/12`, or another app
/// opening the link with Sylvra (Mina's *Review in Sylvra*). The pull request opens as if picked in the inbox, also
/// when the inbox does not list it.
extension RootScreen {
    func openPullRequest(link url: URL) {
        guard let id = PullRequestReference.links(in: url.absoluteString).first else { return }
        let inbox = environment.inbox
        Task {
            if inbox.summary(for: id) == nil, let summary = try? await inbox.repositoryLoader?.pullRequest(id) {
                inbox.remember(summary)
            }
            NSApplication.shared.activate()
            showPullRequest(id)
        }
    }
}
