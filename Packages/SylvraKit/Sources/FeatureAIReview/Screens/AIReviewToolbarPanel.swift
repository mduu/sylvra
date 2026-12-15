import DesignSystem
import SwiftUI
import SylvraCore

/// "✦ ▾" toolbar button on the AI gradient: one click runs, the menu sets models and effort per PR (container).
public struct AIReviewToolbarPanel: View {
    private let model: AIReviewModel
    private let pullRequest: PullRequestSummary?
    private let pullRequestBody: String

    public init(model: AIReviewModel, pullRequest: PullRequestSummary?, pullRequestBody: String) {
        self.model = model
        self.pullRequest = pullRequest
        self.pullRequestBody = pullRequestBody
    }

    public var body: some View {
        // Its own gradient capsule instead of the toolbar glass: the AI review is the most important action.
        // Constant size: toolbar items that change width while the window is full can make AppKit's constraint
        // pass loop. Progress is shown by the activity indicator and the inspector (no pulse: a review runs for
        // minutes, and an endless effect in the toolbar redraws the window chrome all that time).
        HStack(spacing: 0) {
            Button(action: run) {
                Image(systemName: "sparkles")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 44, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .accessibilityLabel("AI Review")
            Rectangle()
                .fill(.white.opacity(0.45))
                .frame(width: 1, height: 16)
            // Its own view: an open menu that is rebuilt loses its highlighted item, and the window redraws often
            // (another review's progress, a pull request refreshing).
            AIReviewSettingsMenu(model: model, pullRequestID: pullRequest?.id)
                .equatable()
        }
        .foregroundStyle(.white)
        .background(AIAccent.prominentFill, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.18)))
        .opacity(isEnabled ? 1 : 0.5)
        .disabled(!isEnabled)
        // The hints sheet, opened from the inspector or the menu; the toolbar is always there to present it.
        .sheet(isPresented: editingHints) { hintsSheet }
        .help(
            model.isOutdated(pullRequest?.id)
                ? "New commits since the last AI review — run it again (⌘⇧R)"
                : "Run an AI review with the local agent (⌘⇧R)"
        )
    }

    private var isEnabled: Bool { pullRequest != nil && !isRunning }

    private var editingHints: Binding<Bool> {
        Binding(
            get: { model.editingHintsFor != nil && model.editingHintsFor == pullRequest?.id },
            set: { if !$0 { model.editingHintsFor = nil } })
    }

    @ViewBuilder private var hintsSheet: some View {
        if let pullRequest {
            ReviewHintsSheet(
                hints: model.hints(for: pullRequest.id),
                save: { hints in
                    model.setHints(hints, for: pullRequest.id)
                    model.editingHintsFor = nil
                },
                saveAndRun: isRunning
                    ? nil
                    : { hints in
                        model.setHints(hints, for: pullRequest.id)
                        model.editingHintsFor = nil
                        run()
                    },
                cancel: { model.editingHintsFor = nil })
        }
    }

    private func run() {
        guard let pullRequest else { return }
        Task { await model.run(pullRequest.id, title: pullRequest.title, body: pullRequestBody) }
    }

    private var isRunning: Bool { model.runState == .running }
}

/// The "▾" menu: models, effort and parallel agents for a pull request. Rebuilt only when its own settings change,
/// so it stays usable while the window updates around it.
struct AIReviewSettingsMenu: View, @MainActor Equatable {
    let model: AIReviewModel
    let pullRequestID: PullRequestID?

    var body: some View {
        Menu {
            items
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .bold))
                .frame(width: 32, height: 34)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel("AI review settings")
    }

    /// Models, effort and parallel agents for this pull request.
    @ViewBuilder private var items: some View {
        if let id = pullRequestID {
            let settings = model.settings(for: id)
            Section("Models") {
                ForEach(AIReviewModel.availableModels, id: \.self) { name in
                    Toggle(
                        name.capitalized,
                        isOn: Binding(
                            get: { settings.models.contains(name) }, set: { _ in model.toggleModel(name, for: id) })
                    )
                }
            }
            // One effort per selected model (e.g. Opus high, Fable medium).
            ForEach(settings.models, id: \.self) { name in
                Picker(
                    settings.models.count > 1 ? "\(name.capitalized) effort" : "Effort",
                    selection: Binding(
                        get: { settings.effort(for: name) },
                        set: { effort in
                            var updated = settings
                            updated.setEffort(effort, for: name)
                            model.setSettings(updated, for: id)
                        })
                ) {
                    ForEach(AIReviewModel.efforts, id: \.self) { Text($0.capitalized).tag($0) }
                }
            }
            Picker(
                "Parallel agents",
                selection: Binding(
                    get: { settings.maxParallelAgents },
                    set: { count in
                        var updated = settings
                        updated.maxParallelAgents = count
                        model.setSettings(updated, for: id)
                    })
            ) {
                ForEach([1, 2, 3, 4, 6], id: \.self) { Text("\($0)").tag($0) }
            }
            Divider()
            // One title: the menu isn't rebuilt when the hints change.
            Button("Hints for the Reviewers…") { model.editHints(for: id) }
            Divider()
            Button("Save as default for all PRs") { model.defaultSettings = settings }
        }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.model === rhs.model && lhs.pullRequestID == rhs.pullRequestID
    }
}
