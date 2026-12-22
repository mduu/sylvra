import DesignSystem
import SwiftUI
import SylvraCore

/// One pull request in the inbox (pure, presentational).
struct InboxRowView: View {
    let pullRequest: PullRequestSummary
    /// The reviewer acted last: the row steps back and says so.
    var isWaitingOnOthers = false
    /// A merged pull request's delivery (`nil`: none known).
    var delivery: DeliveryBadge?
    /// Hidden by the filters, listed only while they are revealed: dimmed, with a crossed-out eye.
    var isHidden = false
    /// Selected rows sit on the accent color: brand-colored text would vanish into it.
    @Environment(\.backgroundProminence) private var backgroundProminence
    @Environment(\.inboxSelection) private var selection

    /// Also while the list isn't focused: the sidebar then still tints the selection with the accent color, but
    /// reports a standard background.
    private var isOnSelection: Bool {
        Self.isOnSelection(pullRequest.id, selection: selection, prominence: backgroundProminence)
    }

    static func isOnSelection(
        _ id: PullRequestID, selection: PullRequestID?, prominence: BackgroundProminence
    ) -> Bool {
        prominence == .increased || selection == id
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AvatarView(pullRequest.author, size: 26)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    // The number is how reviewers find a PR again: big, before the title.
                    Text(verbatim: "#\(pullRequest.id.number)")
                        .font(.body.weight(.bold).monospacedDigit())
                        .foregroundStyle(
                            isOnSelection ? AnyShapeStyle(.primary) : AnyShapeStyle(SylvraColor.brandPrimary)
                        )
                        .fixedSize()
                    if isHidden {
                        Image(systemName: "eye.slash").font(.caption).foregroundStyle(.secondary)
                            .help("Hidden by the filters")
                    }
                    Text(pullRequest.title)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    if pullRequest.isDraft {
                        Text("Draft")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                    }
                    stateBadge
                }
                HStack(spacing: 6) {
                    Text(verbatim: pullRequest.id.repository)
                    Text(verbatim: "+\(pullRequest.additions) −\(pullRequest.deletions)")
                        .monospacedDigit()
                    CheckStateBadge(pullRequest.checkState)
                    if let stack = pullRequest.stack { StackBadge(stack: stack) }
                    if let comments = pullRequest.commentCount, comments > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "bubble.left")
                            Text(verbatim: "\(comments)").monospacedDigit()
                        }
                        .help("\(comments) comments and code discussions")
                    }
                    Spacer(minLength: 0)
                    Text(pullRequest.updatedAt, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                activityLabel
                if let delivery { DeliveryBadgeView(badge: delivery) }
            }
        }
        .padding(.vertical, 3)
        .opacity((isWaitingOnOthers || isHidden) && !isOnSelection ? 0.55 : 1)
    }

    /// Merged or closed: lists searched on GitHub mix them with open ones.
    @ViewBuilder private var stateBadge: some View {
        switch pullRequest.state {
        case .merged:
            stateLabel(
                "Merged", systemImage: "arrow.triangle.merge",
                color: isOnSelection ? .primary : SylvraColor.brandPrimary)
        case .closed: stateLabel("Closed", systemImage: "xmark.circle", color: .secondary)
        case .open, nil: EmptyView()
        }
    }

    private func stateLabel(_ title: LocalizedStringKey, systemImage: String, color: Color) -> some View {
        Label(title, systemImage: systemImage)
            .labelStyle(.titleAndIcon)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(color.opacity(0.12), in: Capsule())
            .fixedSize()
    }

    @ViewBuilder private var activityLabel: some View {
        if isWaitingOnOthers, let since = pullRequest.viewerActivity?.lastActionAt {
            Label {
                Text(
                    "Waiting on others · you \(since, format: .relative(presentation: .numeric, unitsStyle: .narrow))"
                )
            } icon: {
                Image(systemName: "hourglass")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .help("You commented or reviewed last — nothing to do until someone responds")
        } else if pullRequest.viewerActivity?.hasNewActivity == true {
            Label("New activity since your last comment", systemImage: "circle.fill")
                .font(.caption2.weight(.medium))
                .imageScale(.small)
                .foregroundStyle(isOnSelection ? AnyShapeStyle(.primary) : AnyShapeStyle(SylvraColor.brandPrimary))
                .lineLimit(1)
        }
    }
}

extension EnvironmentValues {
    /// The inbox's selected pull request, so a row can tell it sits on the selection.
    @Entry var inboxSelection: PullRequestID?
}

/// The layer of a stack: `2/4`, or only the symbol when the stack is derived from the listed pull requests.
struct StackBadge: View {
    let stack: StackMembership

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "square.stack.3d.up")
            if let size = stack.size {
                Text(verbatim: "\(stack.position)/\(size)").monospacedDigit()
            }
        }
        .help(help)
    }

    private var help: String {
        if let size = stack.size {
            return String(localized: "Layer \(stack.position) of \(size) in a stack")
        }
        return String(localized: "Layer \(stack.position) of a stack: builds on the pull request above it")
    }
}

#Preview {
    List {
        ForEach((DemoInboxLoader.sections[.myTeams] ?? []) + (DemoInboxLoader.sections[.recentlyClosed] ?? [])) {
            InboxRowView(pullRequest: $0, isWaitingOnOthers: $0.isWaitingOnOthers)
        }
    }
    .frame(width: 280)
}
