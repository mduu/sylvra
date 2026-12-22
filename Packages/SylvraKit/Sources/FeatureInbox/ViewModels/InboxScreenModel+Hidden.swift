import SylvraCore

/// Revealing what the filters hide, to show some of it again (see `PullRequestFilter.revealsHidden`).
extension InboxScreenModel {
    /// The filters as they hide things, also while hidden ones are revealed (for the count of hidden ones).
    var hidingFilter: PullRequestFilter {
        var filter = activeFilter
        filter.revealsHidden = false
        return filter
    }

    /// Hidden by the preferences but listed for now (dimmed in the list).
    public func isRevealedHidden(_ pullRequest: PullRequestSummary) -> Bool {
        filter.revealsHidden && activeFilter.hidesByPreference(pullRequest)
    }

    public func toggleRevealsHidden() {
        filter.revealsHidden.toggle()
    }
}
