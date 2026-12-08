import AppKit
import DesignSystem
import SwiftUI

/// What creating team settings needs (wired by the app): the publisher and the repositories the user works with.
public struct TeamSettingsCreation: Sendable {
    let publisher: any TeamSettingsPublishing
    let repositories: @MainActor @Sendable () -> [String]

    public init(
        publisher: any TeamSettingsPublishing, repositories: @escaping @MainActor @Sendable () -> [String]
    ) {
        self.publisher = publisher
        self.repositories = repositories
    }
}

/// *Settings › AI review › Team settings*: what `.github/sylvra.yml` is, its reference, and creating it for a
/// repository as a pull request.
public struct TeamSettingsSection: View {
    let creation: TeamSettingsCreation?
    let bar: ReadinessBar
    let language: String
    @State private var isCreating = false

    public init(creation: TeamSettingsCreation?, bar: ReadinessBar, language: String) {
        self.creation = creation
        self.bar = bar
        self.language = language
    }

    public var body: some View {
        Section {
            HStack {
                if let documentation = TeamSettings.documentation {
                    Link("Documentation", destination: documentation)
                }
                Spacer()
                if creation != nil {
                    Button("Create for a Repository…") { isCreating = true }
                }
            }
        } header: {
            Text("Team settings")
        } footer: {
            Text(
                "A team sets once how Sylvra reviews its repository, in \(TeamSettings.path): a minimum bar, the "
                    + "fix loop, hints, paths to skip or to look at closely, the rating comment and the review's "
                    + "language — the same for everyone, in the app, the command line tool and the skills.")
        }
        .sheet(isPresented: $isCreating) {
            if let creation {
                TeamSettingsSheet(
                    creation: creation, content: TeamSettings.template(bar: bar, language: language)
                ) { isCreating = false }
            }
        }
    }
}

/// Creates a repository's team settings as a pull request: pick the repository, adjust the file (checked as you
/// type), open the pull request.
struct TeamSettingsSheet: View {
    let creation: TeamSettingsCreation
    @State var content: String
    let close: () -> Void
    @State private var repository = ""
    @State private var state: PublishState = .editing

    enum PublishState: Equatable {
        case editing, opening
        case opened(URL)
        case failed(String)
    }

    init(creation: TeamSettingsCreation, content: String, close: @escaping () -> Void) {
        self.creation = creation
        _content = State(initialValue: content)
        self.close = close
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Create Team Settings").font(.title3.weight(.semibold))
            Text(
                "Sylvra opens a pull request that adds \(TeamSettings.path) on a new branch, with your GitHub "
                    + "account. The team decides in its review."
            )
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            repositoryField
            TextEditor(text: $content)
                .font(.body.monospaced())
                .frame(minHeight: 280)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(SylvraColor.codeSurface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(SylvraColor.codeHairline))
            problemsLine
            stateLine
            HStack {
                if let documentation = TeamSettings.documentation {
                    Link("Documentation", destination: documentation)
                }
                Spacer()
                // Closing can't stop a pull request on its way: wait for it.
                Button(isOpened ? "Done" : "Cancel", action: close).keyboardShortcut(.cancelAction)
                    .disabled(state == .opening)
                if !isOpened {
                    Button("Open Pull Request") { open() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canOpen)
                }
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private var repositoryField: some View {
        HStack {
            TextField("Repository", text: $repository, prompt: Text(verbatim: "owner/name"))
            let known = creation.repositories()
            if !known.isEmpty {
                Menu("Choose") {
                    ForEach(known, id: \.self) { name in Button(name) { repository = name } }
                }
                .fixedSize()
            }
        }
    }

    @ViewBuilder private var problemsLine: some View {
        let problems = TeamSettings.parse(content).problems
        if !problems.isEmpty {
            Label(problems.joined(separator: "\n"), systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(SylvraColor.statusWarning)
        }
    }

    @ViewBuilder private var stateLine: some View {
        switch state {
        case .editing: EmptyView()
        case .opening:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Opening the pull request…").foregroundStyle(.secondary)
            }
        case .opened(let url):
            HStack(spacing: 6) {
                Label("Pull request opened", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
                Link("Open on GitHub", destination: url)
            }
        case .failed(let message):
            Text(message).font(.caption).foregroundStyle(SylvraColor.statusCritical)
        }
    }

    private var isOpened: Bool { if case .opened = state { true } else { false } }

    private var canOpen: Bool {
        state != .opening && repository.split(separator: "/").count == 2
            && TeamSettings.parse(content).problems.isEmpty
    }

    private func open() {
        let name = repository.trimmingCharacters(in: .whitespaces)
        let text = content
        state = .opening
        Task {
            do {
                state = .opened(try await creation.publisher.openPullRequest(repository: name, content: text))
            } catch TeamSettingsPublishError.exists(let url) {
                state = .failed(String(localized: "\(name) already has \(TeamSettings.path): \(url.absoluteString)"))
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }
}

#Preview {
    TeamSettingsSheet(
        creation: TeamSettingsCreation(publisher: DemoTeamSettingsPublisher()) { ["acme/billing", "acme/shop"] },
        content: TeamSettings.template(bar: .strict, language: "English")
    ) {}
}
