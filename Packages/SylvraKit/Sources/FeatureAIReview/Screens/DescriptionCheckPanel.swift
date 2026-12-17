import DesignSystem
import SwiftUI
import SylvraCore

/// The AI review's check of the pull request's description against the diff (container), placed by the app next
/// to the description in the overview. Hidden until a review rated it. Marked with the AI accent.
public struct DescriptionCheckPanel: View {
    private let model: AIReviewModel
    private let pullRequestID: PullRequestID?

    public init(model: AIReviewModel, pullRequestID: PullRequestID?) {
        self.model = model
        self.pullRequestID = pullRequestID
    }

    public var body: some View {
        if let id = pullRequestID, let assessment = model.results[id]?.pullRequestDescription {
            DescriptionFitLine(assessment: assessment, isExpanded: true)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AIAccent.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(AIAccent.border.opacity(0.45)))
        }
    }
}
