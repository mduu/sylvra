import DesignSystem
import SwiftUI

/// A sign of slop below its place in the diff (pure): one quiet line; a click shows why and offers a review
/// comment to start from (`comment`), which the reviewer edits before posting.
public struct SlopMarkLine: View {
    let mark: SlopMark
    let comment: () -> Void
    @State private var isExpanded = false

    public init(mark: SlopMark, comment: @escaping () -> Void) {
        self.mark = mark
        self.comment = comment
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.snappy) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "scribble.variable").foregroundStyle(SylvraColor.statusWarning)
                    Text("Sign of slop").aiFont(.caption, weight: .semibold)
                    Text(mark.sign.title).lineLimit(isExpanded ? nil : 1).truncationMode(.tail)
                    Spacer(minLength: 4)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isExpanded ? "Hide the details" : "Why, and a comment to start from")
            if isExpanded {
                if !mark.sign.rationale.isEmpty {
                    Text(mark.sign.rationale).fixedSize(horizontal: false, vertical: true)
                }
                Text(mark.sign.commentBody)
                    .italic()
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 8)
                    .overlay(alignment: .leading) { Rectangle().fill(AIAccent.border.opacity(0.5)).frame(width: 2) }
                    .textSelection(.enabled)
                Button("Comment", systemImage: "text.bubble", action: comment)
                    .controlSize(.small)
                    .help("Start a review comment from this suggestion — nothing is posted until you do")
            }
        }
        .aiFont(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AIAccent.lineGradient(opacity: 0.08), in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(AIAccent.border.opacity(0.35)))
    }
}

#Preview {
    SlopMarkLine(
        mark: SlopMark(
            sign: SlopSign(
                title: "Doc comment promises more than the code does",
                rationale: "CSVEncoder claims RFC 4180, but values are not escaped.",
                evidence: [CodeLocationText(path: "Sources/Export/CSVEncoder.swift", startLine: 3, endLine: 3)],
                comment: "The doc comment says RFC 4180, but values aren't escaped yet. Escape them or drop the claim?"),
            location: CodeLocationText(path: "Sources/Export/CSVEncoder.swift", startLine: 3, endLine: 3))
    ) {}
    .frame(width: 520)
    .padding()
}
