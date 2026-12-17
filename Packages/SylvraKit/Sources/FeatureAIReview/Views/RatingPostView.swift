import DesignSystem
import SwiftUI

/// Posting the review's rating and knowledge to the pull request (pure): asked after a review, otherwise a quiet
/// button; then its progress, the link to the posted comment or the error.
struct RatingPostView: View {
    let state: RatingPost.State?
    /// Whether the change meets the user's bar; below it they likely keep working before posting.
    let readiness: PostReadiness?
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
            if let readiness { ReadinessLine(readiness: readiness) }
            if isOwnPullRequest, !postsAutomatically {
                Toggle("Always post on my own pull requests", isOn: $always)
                    .toggleStyle(.checkbox)
                    .aiFont(.caption)
                    .help("Only when a review meets your bar; can be turned off in Settings › AI review")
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

/// Meets the bar, or what keeps it below (pure): then working on is likely better than posting.
struct ReadinessLine: View {
    let readiness: PostReadiness

    var body: some View {
        Label {
            Text(RatingPostView.readinessText(readiness)).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: readiness.isReady ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(readiness.isReady ? SylvraColor.diffAdded : SylvraColor.statusWarning)
        }
        .aiFont(.caption)
    }
}

extension RatingPostView {
    /// Whole sentences per case, so they can be translated.
    static func readinessText(_ readiness: PostReadiness) -> String {
        let bar = readiness.bar.label.lowercased()
        let gaps = readiness.gaps.joined(separator: ", ")
        switch (readiness.isReady, readiness.isTeamBar) {
        case (true, true): return String(localized: "Meets the team's \(bar) bar")
        case (true, false): return String(localized: "Meets your \(bar) bar")
        case (false, true): return String(localized: "Below the team's \(bar) bar: \(gaps)")
        case (false, false): return String(localized: "Below your \(bar) bar: \(gaps)")
        }
    }
}

private let previewResult: ReviewResult = {
    var result = ReviewResult(summary: "Adds a CSV export.")
    result.mergeability = MergeabilityAssessment(level: .good)
    result.slop = SlopAssessment(level: .some)
    return result
}()

#Preview {
    VStack(alignment: .leading, spacing: 16) {
        RatingPostView(
            state: .offered, readiness: PostReadiness(previewResult, bar: .strict), isOwnPullRequest: true,
            postsAutomatically: false, post: { _ in }, dismiss: {})
        RatingPostView(
            state: .posting, readiness: nil, isOwnPullRequest: false, postsAutomatically: false, post: { _ in },
            dismiss: {})
        RatingPostView(
            state: .posted(URL(string: "https://github.com")), readiness: nil, isOwnPullRequest: false,
            postsAutomatically: false,
            post: { _ in }, dismiss: {})
        RatingPostView(
            state: .failed("Not signed in"), readiness: nil, isOwnPullRequest: false, postsAutomatically: false,
            post: { _ in },
            dismiss: {})
        RatingPostView(
            state: nil, readiness: nil, isOwnPullRequest: false, postsAutomatically: false, post: { _ in }, dismiss: {})
    }
    .padding()
    .frame(width: 340)
}
