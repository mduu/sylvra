import SwiftUI
import SylvraCore
import Testing

@testable import FeatureInbox

/// The selected row's brand-colored number would vanish into the accent-tinted selection.
@MainActor
struct InboxRowSelectionTests {
    private let id = PullRequestID(owner: "acme", repository: "billing", number: 812)

    @Test func theSelectedRowCountsAsOnTheSelectionAlsoWhileTheListIsNotFocused() {
        #expect(InboxRowView.isOnSelection(id, selection: id, prominence: .standard))
        #expect(InboxRowView.isOnSelection(id, selection: nil, prominence: .increased))
        #expect(!InboxRowView.isOnSelection(id, selection: nil, prominence: .standard))
        let other = PullRequestID(owner: "acme", repository: "billing", number: 813)
        #expect(!InboxRowView.isOnSelection(id, selection: other, prominence: .standard))
    }
}
