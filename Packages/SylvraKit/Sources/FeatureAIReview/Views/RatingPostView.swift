import DesignSystem
import SwiftUI

/// Posting the review's rating and knowledge to the pull request (pure): asked after a review, otherwise a quiet
/// button; then its progress, the link to the posted comment or the error.
struct RatingPostView: View {
    let state: RatingPost.State?
    /// The signed-in user wrote the pull request: they may choose to post there automatically.
    let isOwnPullRequest: Bool
    let postsAutomatically: Bool
    let post: (_ always: Bool) -> Void
    let dismiss: () -> Void
    @State private var always = false

    var body: some View {
        switch state {
        case .offered: offer
        case .posting:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Posting the rating to the pull request…").aiFont(.caption).foregroundStyle(.secondary)
            }
        case .posted(let url):
            HStack(spacing: 6) {
                Label("Rating posted to the pull request", systemImage: "checkmark.circle.fill")
                    .aiFont(.caption)
                    .foregroundStyle(.secondary)
                if let url { Link("Open", destination: url).aiFont(.caption) }
                Spacer(minLength: 4)
                Button("Post again") { post(false) }
                    .buttonStyle(.borderless)
                    .aiFont(.caption)
                    .help("Updates the comment with this review's rating")
            }
        case .failed(let message):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Posting the rating failed: \(message)").aiFont(.caption).foregroundStyle(.red).lineLimit(3)
                Spacer(minLength: 4)
                Button("Try again") { post(false) }.controlSize(.small)
            }
        case nil:
            Button("Post Rating to Pull Request", systemImage: "text.bubble") { post(false) }
                .buttonStyle(.borderless)
                .aiFont(.caption)
                .help("Posts the four ratings with their reasons and what to remember as a comment on GitHub")
        }
    }

    private var offer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Post the rating to the pull request?", systemImage: "text.bubble")
                .aiFont(.caption, weight: .semibold)
            Text(
                "A comment on GitHub with the four ratings, their reasons and what to remember. A later review updates it."
            )
            .aiFont(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if isOwnPullRequest, !postsAutomatically {
                Toggle("Always post on my own pull requests", isOn: $always)
                    .toggleStyle(.checkbox)
                    .aiFont(.caption)
                    .help("Can be turned off in Settings › AI review")
            }
            HStack {
                Spacer()
                Button("Not now", action: dismiss).controlSize(.small)
                Button("Post") { post(always) }
                    .buttonStyle(.borderedProminent)
                    .tint(SylvraColor.brandPrimary)
                    .controlSize(.small)
            }
        }
        .padding(10)
        .background(AIAccent.cardBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(AIAccent.border, lineWidth: 1))
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 16) {
        RatingPostView(state: .offered, isOwnPullRequest: true, postsAutomatically: false, post: { _ in }, dismiss: {})
        RatingPostView(state: .posting, isOwnPullRequest: false, postsAutomatically: false, post: { _ in }, dismiss: {})
        RatingPostView(
            state: .posted(URL(string: "https://github.com")), isOwnPullRequest: false, postsAutomatically: false,
            post: { _ in }, dismiss: {})
        RatingPostView(
            state: .failed("Not signed in"), isOwnPullRequest: false, postsAutomatically: false, post: { _ in },
            dismiss: {})
        RatingPostView(state: nil, isOwnPullRequest: false, postsAutomatically: false, post: { _ in }, dismiss: {})
    }
    .padding()
    .frame(width: 340)
}
