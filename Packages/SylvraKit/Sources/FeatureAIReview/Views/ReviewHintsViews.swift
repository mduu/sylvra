import DesignSystem
import SwiftUI

/// The reviewer's hints for a pull request in the inspector header (pure): the hints in the user's accent, or a
/// quiet button to add some.
struct ReviewHintsLine: View {
    let hints: [String]
    let edit: () -> Void

    var body: some View {
        if hints.isEmpty {
            Button("Add Hints for the Reviewers…", systemImage: "text.bubble", action: edit)
                .buttonStyle(.borderless)
                .aiFont(.caption)
                .help("Points the AI reviewers should look at, e.g. whether fewer files would do")
        } else {
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Your hints", systemImage: "text.bubble")
                        .aiFont(.caption2, weight: .semibold)
                        .foregroundStyle(.secondary)
                    ForEach(Array(hints.enumerated()), id: \.offset) { _, hint in
                        Text(hint).aiFont(.caption).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(8)
                .background(UserAccent.bubbleBackground, in: RoundedRectangle(cornerRadius: 8))
                .userOutline(cornerRadius: 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Every review of this pull request uses them; click to change")
        }
    }
}

/// What the reviewers say about each hint (pure): the user's own hints in their accent, the team's (from
/// `.github/sylvra.yml`) apart, the answers as AI output.
struct HintAnswersView: View {
    let answers: [HintAnswer]
    /// The hints the user gave; the others came from the team settings.
    let ownHints: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            section("Your hints", answers.filter { ownHints.contains($0.hint) }, isOwn: true)
            section("Team hints", answers.filter { !ownHints.contains($0.hint) }, isOwn: false)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AIAccent.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .aiOutline(cornerRadius: 10)
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ answers: [HintAnswer], isOwn: Bool) -> some View {
        if !answers.isEmpty {
            Label(title, systemImage: isOwn ? "text.bubble" : "person.3")
                .aiFont(.caption, weight: .semibold)
                .foregroundStyle(.secondary)
            ForEach(Array(answers.enumerated()), id: \.offset) { _, answer in
                VStack(alignment: .leading, spacing: 6) {
                    hint(answer.hint, isOwn: isOwn)
                    if answer.answers.isEmpty {
                        Text("No reviewer answered this hint.").aiFont(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(Array(answer.answers.enumerated()), id: \.offset) { _, reply in
                        VStack(alignment: .leading, spacing: 2) {
                            if answer.answers.count > 1 {
                                Text(reply.model.capitalized).aiFont(.caption2, weight: .semibold)
                                    .foregroundStyle(.secondary)
                            }
                            Text(reply.text).aiFont(.caption).fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        }
    }

    /// The user's hint in their accent; the team's plain.
    @ViewBuilder
    private func hint(_ text: String, isOwn: Bool) -> some View {
        let label = Text(text)
            .aiFont(.callout, weight: .semibold)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        if isOwn {
            label
                .background(UserAccent.bubbleBackground, in: RoundedRectangle(cornerRadius: 6))
                .userOutline(cornerRadius: 6)
        } else {
            label.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

/// Edits a pull request's hints, one per line; saving, or saving and running the review.
struct ReviewHintsSheet: View {
    @State var text: String
    let save: ([String]) -> Void
    let saveAndRun: (([String]) -> Void)?
    let cancel: () -> Void
    @FocusState private var isFocused: Bool

    init(
        hints: [String], save: @escaping ([String]) -> Void, saveAndRun: (([String]) -> Void)?,
        cancel: @escaping () -> Void
    ) {
        _text = State(initialValue: hints.joined(separator: "\n"))
        self.save = save
        self.saveAndRun = saveAndRun
        self.cancel = cancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Hints for the Reviewers").font(.title3.weight(.semibold))
            Text(
                "One per line. The review still covers everything; each hint gets extra attention and an answer. "
                    + "Every review of this pull request uses them until you remove them."
            )
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Could this be done with fewer changed files?")
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $text)
                    .focused($isFocused)
                    .scrollContentBackground(.hidden)
                    .padding(.vertical, 8)
            }
            .frame(minHeight: 110)
            .padding(.horizontal, 4)
            .userInputField(cornerRadius: 8, isFocused: isFocused)
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Save") { save(hints) }
                if let saveAndRun {
                    Button("Save and Run Review") { saveAndRun(hints) }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .tint(SylvraColor.brandPrimary)
                }
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear { isFocused = true }
    }

    private var hints: [String] { text.components(separatedBy: .newlines) }
}

#Preview("Hints") {
    VStack(alignment: .leading, spacing: 16) {
        ReviewHintsLine(hints: []) {}
        ReviewHintsLine(hints: ["Could this be done with fewer changed files?", "Is the cache thread-safe?"]) {}
        HintAnswersView(
            answers: [
                HintAnswer(
                    hint: "Could this be done with fewer changed files?",
                    answers: [
                        .init(
                            model: "opus", text: "Yes: the three adapters could share one mapper; 4 files instead of 9."
                        ),
                        .init(model: "fable", text: "Mostly: the migration and the API change belong together."),
                    ]),
                HintAnswer(
                    hint: "Check that every new endpoint has an authorization test",
                    answers: [.init(model: "opus", text: "Both new endpoints have one.")]),
            ], ownHints: ["Could this be done with fewer changed files?"])
    }
    .padding()
    .frame(width: 360)
}

#Preview("Sheet") {
    ReviewHintsSheet(hints: [], save: { _ in }, saveAndRun: { _ in }, cancel: {})
}
