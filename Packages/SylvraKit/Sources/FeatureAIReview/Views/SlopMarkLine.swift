import DesignSystem
import SwiftUI

/// The signs of slop at one place in the diff, below its line (pure): one quiet line; a click shows why and, per
/// sign, a review comment to start from (`comment`), which the reviewer edits before posting.
public struct SlopMarkLine: View {
    let marks: [SlopMark]
    let comment: (SlopMark) -> Void
    @State private var isExpanded = false

    public init(marks: [SlopMark], comment: @escaping (SlopMark) -> Void) {
        self.marks = marks
        self.comment = comment
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.snappy) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "scribble.variable").foregroundStyle(SylvraColor.statusWarning)
                    Text(marks.count == 1 ? "Sign of slop" : "\(marks.count) signs of slop")
                        .aiFont(.caption, weight: .semibold)
                    if !isExpanded, let first = marks.first {
                        Text(first.sign.title).lineLimit(1).truncationMode(.tail)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .help(isExpanded ? "Hide the details" : "Why, and a comment to start from")
            if isExpanded {
                ForEach(marks) { mark in
                    details(mark)
                    if mark.id != marks.last?.id { Divider() }
                }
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

    private func details(_ mark: SlopMark) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(mark.sign.title).aiFont(.caption, weight: .semibold).fixedSize(horizontal: false, vertical: true)
            if !mark.sign.rationale.isEmpty {
                Text(mark.sign.rationale).fixedSize(horizontal: false, vertical: true)
            }
            Text(mark.sign.commentBody)
                .italic()
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 8)
                .overlay(alignment: .leading) { Rectangle().fill(AIAccent.border.opacity(0.5)).frame(width: 2) }
                .textSelection(.enabled)
            Button("Comment", systemImage: "text.bubble") { comment(mark) }
                .controlSize(.small)
                .help("Start a review comment from this suggestion — nothing is posted until you do")
        }
    }
}

#Preview {
    SlopMarkLine(
        marks: [
            SlopMark(
                sign: SlopSign(
                    title: "Doc comment promises more than the code does",
                    rationale: "CSVEncoder claims RFC 4180, but values are not escaped.",
                    evidence: [CodeLocationText(path: "Sources/Export/CSVEncoder.swift", startLine: 3, endLine: 3)],
                    comment:
                        "The doc comment says RFC 4180, but values aren't escaped yet. Escape them or drop the claim?"),
                location: CodeLocationText(path: "Sources/Export/CSVEncoder.swift", startLine: 3, endLine: 3))
        ]
    ) { _ in }
    .frame(width: 520)
    .padding()
}
