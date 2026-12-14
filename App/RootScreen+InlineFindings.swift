import DesignSystem
import FeatureAIReview
import FeatureReview
import SwiftUI
import SylvraCore

/// What the diff shows below a line: review threads, discussion markers, AI findings and signs of slop.
extension RootScreen {
    /// Review threads, and the selected AI finding as an inline card at its last line.
    @ViewBuilder
    func lineAccessoryContent(at location: CodeLocation) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ReviewThreadsPanel(model: environment.review, location: location)
            if environment.chat.isDiscussed(location, in: selectedID) {
                DiscussionMarkerView(open: openChat)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }
            if location.side == .right {
                slopLines(at: location)
                // Done findings ending here (not opened): one quiet line each, a click opens the card again.
                ForEach(doneFindings(endingAt: location)) { finding in
                    DoneFindingLine(finding: finding) {
                        withAnimation(.snappy) { environment.aiReview.selectedFindingID = finding.id }
                    }
                    .padding(.vertical, 3)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: 520, alignment: .leading)
                }
            }
            if location.side == .right, let finding = selectedFinding, location.path == finding.path,
                location.line == finding.endLine
            {
                InlineFindingCard(
                    finding: finding,
                    originalLines: environment.diff.text(
                        at: CodeLocation(
                            path: finding.path, line: finding.endLine, side: .right, startLine: finding.startLine)),
                    ideName: selection.map { environment.openInIDE.preferredIDE(for: $0.id).name },
                    actions: FindingActions(
                        turnIntoComment: { startComment(from: finding, reveal: false) },
                        askInChat: {
                            if let id = selection?.id { environment.chat.ask(aboutFinding: finding.title, for: id) }
                            environment.aiReview.tab = .chat
                            isInspectorPresented = true
                        },
                        openInIDE: {
                            guard let id = selection?.id else { return }
                            Task { await environment.openInIDE.open(id, file: finding.path, line: finding.startLine) }
                        },
                        done: { withAnimation(.snappy) { environment.aiReview.markDone(finding) } },
                        dismiss: { withAnimation(.snappy) { environment.aiReview.dismiss(finding) } },
                        isDone: environment.aiReview.isDone(finding),
                        reopen: { withAnimation(.snappy) { environment.aiReview.reopen(finding) } }
                    )
                )
                .padding(.vertical, 10)
                .padding(.horizontal, 12)
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
        .animation(.snappy, value: environment.aiReview.selectedFindingID)
    }

    /// Signs of slop whose place ends on this line, as one line however many there are.
    @ViewBuilder
    private func slopLines(at location: CodeLocation) -> some View {
        let marks = environment.aiReview.slopMarks(endingAt: location.path, line: location.line, for: selectedID)
        if !marks.isEmpty {
            SlopMarkLine(marks: marks) { startComment(from: $0) }
                .padding(.vertical, 3)
                .padding(.horizontal, 12)
                .frame(maxWidth: 520, alignment: .leading)
        }
    }

    /// A review comment on a sign of slop's place, from the AI's suggestion (the reviewer edits it).
    func startComment(from mark: SlopMark) {
        let location = mark.codeLocation
        environment.review.draft = CommentDraft(
            location: location, lineText: environment.diff.text(at: location), body: mark.sign.commentBody)
        Task { await environment.review.rewriteDraft() }
    }

    func doneFindings(endingAt location: CodeLocation) -> [ReviewFinding] {
        environment.aiReview.findings(in: location.path, for: selectedID).filter {
            $0.endLine == location.line && $0.id != environment.aiReview.selectedFindingID
                && environment.aiReview.isDone($0)
        }
    }

    var selectedFinding: ReviewFinding? {
        guard let id = environment.aiReview.selectedFindingID else { return nil }
        return environment.aiReview.findings(for: selectedID).first { $0.id == id }
    }
}
