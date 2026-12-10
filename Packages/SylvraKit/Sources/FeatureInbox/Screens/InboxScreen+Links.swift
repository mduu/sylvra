import AppKit
import DesignSystem
import SwiftUI
import SylvraCore
import UniformTypeIdentifiers

/// Pull request links from a chat or an e-mail: ⌘V on the inbox or dropping them on it puts them on the to-do
/// list and opens the first.
extension InboxScreen {
    func pasteLinks(_ providers: [NSItemProvider]) {
        // The pasteboard holds the text as copied (a link, or a whole message with links in it).
        guard let text = NSPasteboard.general.string(forType: .string), InboxScreenModel.holdsPullRequestLinks(text)
        else { return }
        addLinks(text)
    }

    func dropLinks(_ urls: [URL]) {
        let text = urls.map(\.absoluteString).joined(separator: "\n")
        guard InboxScreenModel.holdsPullRequestLinks(text) else { return }
        addLinks(text)
    }

    private func addLinks(_ text: String) {
        Task {
            if let first = await model.addTodos(linkedIn: text) {
                withAnimation(.snappy) { selection = first }
            }
        }
    }

    @ViewBuilder var linkStatusView: some View {
        switch model.linkStatus {
        case .adding(let count):
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(count == 1 ? "Adding the pull request to To-Do…" : "Adding \(count) pull requests to To-Do…")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(6)
        case .failed(let message):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(SylvraColor.accentGold)
                Text(message).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                Spacer(minLength: 4)
                Button("Dismiss", systemImage: "xmark") { model.dismissLinkStatus() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(8)
        case nil:
            EmptyView()
        }
    }
}
