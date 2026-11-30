import DesignSystem
import SwiftUI
import SylvraCore

/// Pull requests of the inbox repositories found on GitHub (container): closed and merged ones in place of the
/// inbox sections, or — below them — the ones a number or link in the search names, whatever their state.
struct GitHubSearchContent<RowMenu: View>: View {
    @Bindable var model: InboxScreenModel
    let search: PullRequestSearchModel
    let mode: InboxScreenModel.GitHubSearchMode
    let rowMenu: (PullRequestSummary) -> RowMenu

    var body: some View {
        let results = model.gitHubSearchResults
        // Below the sections only when it adds something: what they don't list yet, or that nothing was found.
        if mode == .replacesSections || search.loadState != .loaded || !results.isEmpty
            || search.pullRequests.isEmpty
        {
            section(results)
        }
    }

    private func section(_ results: [PullRequestSummary]) -> some View {
        Section {
            switch search.loadState {
            case .loading:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Searching on GitHub…").font(.caption).foregroundStyle(.secondary)
                }
                .selectionDisabled()
            case .failed(let message):
                VStack(alignment: .leading, spacing: 6) {
                    Label("Couldn't search on GitHub", systemImage: "exclamationmark.triangle")
                    Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    Button("Try again") { Task { await search.reload() } }
                }
                .selectionDisabled()
            case .loaded:
                if results.isEmpty {
                    Text(
                        mode == .namedPullRequests
                            ? "Not found on GitHub"
                            : search.searchText.isEmpty ? "No pull requests" : "No matching pull requests"
                    )
                    .foregroundStyle(.secondary)
                    .selectionDisabled()
                }
                ForEach(results) { pullRequest in
                    InboxRowView(pullRequest: pullRequest, delivery: model.deliveryBadge?(pullRequest.id))
                        .tag(pullRequest.id)
                        .contextMenu { rowMenu(pullRequest) }
                }
                if mode == .replacesSections, search.canLoadMore { loadMore }
            }
        } header: {
            if search.loadState == .loaded {
                // GitHub's total while pages load on demand; below the sections what is listed.
                SectionHeading(title: title, count: mode == .replacesSections ? search.totalCount : results.count)
            } else {
                Text(title)
            }
        }
    }

    private var title: String {
        switch mode {
        case .namedPullRequests: String(localized: "On GitHub")
        case .replacesSections:
            if search.repositories.isEmpty {
                String(localized: "\(model.filter.state.title) · involving you")
            } else {
                String(localized: "\(model.filter.state.title) · your repositories")
            }
        }
    }

    private var loadMore: some View {
        HStack(spacing: 6) {
            if search.isLoadingMore { ProgressView().controlSize(.small) }
            Button("Load more (\(search.pullRequests.count) of \(search.totalCount))") {
                Task { await search.loadMore() }
            }
            .buttonStyle(.link)
        }
        .font(.caption)
        .selectionDisabled()
        // Scrolling to the end loads the next page.
        .onAppear { Task { await search.loadMore() } }
    }
}
