import DesignSystem
import SwiftUI
import SylvraCore

/// The sidebar content while a repository is open (container): its pull requests in the chosen state (open by
/// default), searched on GitHub and loaded page by page.
struct RepositoryBrowserContent<RowMenu: View>: View {
    @Bindable var model: InboxScreenModel
    let repository: InboxRepository
    let browser: PullRequestSearchModel
    let rowMenu: (PullRequestSummary) -> RowMenu
    @State private var showsRecentlyClosed = true

    /// Reload when the repository, the search, the state or the hidden authors change.
    private struct LoadKey: Equatable {
        let repository: String
        let search: String
        let state: PullRequestStateFilter
        let hiddenAuthors: [String]
    }

    var body: some View {
        Section {
            header
        }
        .task(id: loadKey) { await load() }
        .task(id: recentKey) { if recentKey != nil { await model.loadBrowserRecentlyClosed() } }

        switch browser.loadState {
        case .loading:
            HStack {
                Spacer()
                ProgressView().controlSize(.small)
                Spacer()
            }
            .selectionDisabled()
        case .failed(let message):
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Couldn't load pull requests", systemImage: "exclamationmark.triangle")
                    Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    Button("Try again") { Task { await load() } }
                }
                .selectionDisabled()
            }
        case .loaded:
            loadedContent
        }
    }

    @ViewBuilder private var loadedContent: some View {
        let groups = model.browserGroups
        if groups.isEmpty {
            Text(emptyText)
                .foregroundStyle(.secondary)
                .selectionDisabled()
        }
        ForEach(groups, id: \.title) { group in
            Section {
                ForEach(group.pullRequests) { pullRequest in
                    InboxRowView(
                        pullRequest: pullRequest,
                        isWaitingOnOthers: group.title == String(localized: "Waiting on others"),
                        isHidden: model.isRevealedHidden(pullRequest), localCheckout: model.localCheckout?(pullRequest)
                    )
                    .tag(pullRequest.id)
                    .contextMenu { rowMenu(pullRequest) }
                }
            } header: {
                SectionHeading(
                    title: group.title, count: group.pullRequests.count,
                    isProminent: group.title == String(localized: "Waiting for you"))
            }
        }
        recentlyClosed
        if browser.canLoadMore {
            HStack(spacing: 6) {
                if browser.isLoadingMore { ProgressView().controlSize(.small) }
                Button("Load more (\(browser.pullRequests.count) of \(browser.totalCount))") {
                    Task { await browser.loadMore() }
                }
                .buttonStyle(.link)
            }
            .font(.caption)
            .selectionDisabled()
            // Scrolling to the end loads the next page.
            .onAppear { Task { await browser.loadMore() } }
        }
    }

    /// Closed or merged in the last 7 days, after the open ones (like the inbox's section); folds.
    @ViewBuilder private var recentlyClosed: some View {
        let recent = model.browserRecentlyClosedPullRequests
        if !recent.isEmpty {
            Section(isExpanded: $showsRecentlyClosed) {
                ForEach(recent) { pullRequest in
                    InboxRowView(
                        pullRequest: pullRequest, delivery: model.deliveryBadge?(pullRequest.id),
                        isHidden: model.isRevealedHidden(pullRequest), localCheckout: model.localCheckout?(pullRequest)
                    )
                    .tag(pullRequest.id)
                    .contextMenu { rowMenu(pullRequest) }
                }
            } header: {
                SectionHeading(title: InboxSection.recentlyClosed.title, count: recent.count)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            BackButton("Inbox") { model.closeRepository() }
                .keyboardShortcut(.escape, modifiers: [])
                .help("Back to the inbox (Esc)")
            HStack(alignment: .firstTextBaseline) {
                Text(repository.name).font(.headline)
                Spacer()
                if browser.loadState == .loaded {
                    Text(countText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Text(repository.owner).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .selectionDisabled()
    }

    private var countText: String {
        switch browser.query.state {
        case .open: String(localized: "\(browser.totalCount) open")
        case .closed: String(localized: "\(browser.totalCount) closed")
        case .all: String(localized: "\(browser.totalCount) in all")
        }
    }

    private var emptyText: String {
        if !browser.searchText.isEmpty { return String(localized: "No matching pull requests") }
        return switch browser.query.state {
        case .open: String(localized: "No open pull requests")
        case .closed: String(localized: "No closed pull requests")
        case .all: String(localized: "No pull requests")
        }
    }

    private var loadKey: LoadKey {
        LoadKey(
            repository: repository.id, search: model.searchText.trimmingCharacters(in: .whitespaces),
            state: model.filter.state, hiddenAuthors: model.filter.preferences.hiddenAuthors)
    }

    /// Reload what was closed recently when the repository or the hidden authors change (only with the open list).
    private var recentKey: String? {
        guard model.filter.state == .open else { return nil }
        return repository.id + "|" + model.filter.preferences.hiddenAuthors.joined(separator: ",")
    }

    private func load() async {
        let key = loadKey
        if !key.search.isEmpty {
            // Debounce typing; the task is cancelled when the text changes.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
        }
        await browser.load(matching: key.search, state: key.state, excludingAuthors: key.hiddenAuthors)
    }
}
