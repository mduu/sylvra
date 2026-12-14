import AppKit
import DesignSystem
import SwiftUI
import SylvraCore

/// Chat with the agent about the selected pull request (container).
public struct AIChatPanel: View {
    @Bindable private var model: AIChatModel
    private let pullRequestID: PullRequestID?
    private let jump: (String, Int) -> Void
    private let useAsComment: ((String, CodeLocation) -> Void)?
    @FocusState private var isInputFocused: Bool
    @State private var isImportingFiles = false
    @State private var isAskingForRepository = false
    @State private var repositoryText = ""

    /// - Parameters:
    ///   - jump: shows `path:line` in the diff (wired by the app).
    ///   - useAsComment: turns an answer into a draft comment at the discussed code (wired by the app).
    public init(
        model: AIChatModel, pullRequestID: PullRequestID?, jump: @escaping (String, Int) -> Void,
        useAsComment: ((String, CodeLocation) -> Void)? = nil
    ) {
        self.model = model
        self.pullRequestID = pullRequestID
        self.jump = jump
        self.useAsComment = useAsComment
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let id = pullRequestID {
                ChatSwitcher(model: model, pullRequestID: id)
            }
            ForEach(model.messages(for: pullRequestID)) { message in
                ChatMessageView(
                    message: message,
                    showCode: message.location.map { location in { jump(location.path, location.line) } },
                    useAsComment: commentAction(for: message)
                )
                .id(message.id)
            }
            if model.isSending {
                ChatThinkingView()
            }
            if model.messages(for: pullRequestID).isEmpty, let id = pullRequestID {
                FlowPrompts(prompts: AIChatModel.quickPrompts) { prompt in Task { await model.send(prompt, for: id) } }
            }
            contextChips
            if let id = pullRequestID {
                ChatAttachmentChips(
                    attachments: model.attachments(for: id), preparing: model.preparingRepository,
                    error: model.attachmentError, remove: { model.removeAttachment($0, for: id) },
                    dismissError: { model.attachmentError = nil })
            }
            HStack(alignment: .bottom, spacing: 8) {
                if pullRequestID != nil {
                    attachButton
                }
                TextField("Ask about this pull request…", text: $model.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...5)
                    .focused($isInputFocused)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .userInputField(cornerRadius: 10, isFocused: isInputFocused)
                    .onSubmit(send)
                    // ⇧↩ (like ⌥↩) starts a new line; ↩ sends.
                    .onKeyPress(.return, phases: .down) { press in
                        guard press.modifiers.contains(.shift) else { return .ignored }
                        NSApp.sendAction(
                            #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), to: nil, from: nil)
                        return .handled
                    }
                    .onChange(of: model.inputFocusRequest, initial: true) { old, new in
                        // Also when the panel appears for the request (the inspector was closed).
                        if new > 0, old != new || !isInputFocused { focusInput() }
                    }
                if model.isSending {
                    StopButton(stop: model.cancel)
                } else {
                    SendButton(isEnabled: !model.draft.isEmpty && pullRequestID != nil, send: send)
                }
            }
            // Clear of the scroll bar, which overlays the inspector's right edge.
            .padding(.trailing, 12)
            if let id = pullRequestID {
                ChatOptionsPicker(model: model, pullRequestID: id)
            }
        }
        .environment(
            \.openURL,
            OpenURLAction { url in
                guard url.scheme == "sylvra-code", let reference = CodeReferenceURL(url) else { return .systemAction }
                jump(reference.path, reference.line)
                return .handled
            }
        )
        .animation(.snappy, value: model.chatList(for: pullRequestID))
        .dropDestination(for: URL.self) { urls, _ in
            guard let id = pullRequestID, !urls.isEmpty else { return false }
            Task { await model.attachFiles(urls, for: id) }
            return true
        }
        .fileImporter(
            isPresented: $isImportingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true,
            onCompletion: importFiles)
    }

    private func importFiles(_ result: Result<[URL], any Error>) {
        guard let id = pullRequestID, case .success(let urls) = result else { return }
        Task { await model.attachFiles(urls, for: id) }
    }

    private var attachButton: some View {
        ChatAttachButton(
            canAttachRepository: model.contextRepository != nil && model.preparingRepository == nil,
            attachFiles: { isImportingFiles = true },
            addRepository: {
                repositoryText = pullRequestID.map { "\($0.owner)/" } ?? ""
                isAskingForRepository = true
            }
        )
        .popover(isPresented: $isAskingForRepository, arrowEdge: .top) {
            RepositoryContextPrompt(
                text: $repositoryText,
                add: {
                    isAskingForRepository = false
                    guard let id = pullRequestID else { return }
                    let text = repositoryText
                    Task { await model.attachRepository(text, for: id) }
                },
                cancel: { isAskingForRepository = false })
        }
    }

    @ViewBuilder private var contextChips: some View {
        let chips = [model.context.file, model.context.finding, model.context.code?.label].compactMap { $0 }
        if !chips.isEmpty {
            HStack(spacing: 6) {
                if let code = model.context.code {
                    chip(code.label) { model.context.code = nil }
                }
                if let file = model.context.file {
                    chip((file as NSString).lastPathComponent) { model.context.file = nil }
                }
                if let finding = model.context.finding {
                    chip(finding) { model.context.finding = nil }
                }
            }
        }
    }

    private func chip(_ title: String, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Text(title).lineLimit(1)
            Button(action: remove) { Image(systemName: "xmark") }.buttonStyle(.borderless)
        }
        .aiFont(.caption)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(SylvraColor.brandPrimary.opacity(0.14), in: Capsule())
    }

    /// Answers about discussed code can become a draft comment on that code.
    private func commentAction(for message: AIChatModel.Message) -> (() -> Void)? {
        guard message.role == .assistant, let useAsComment,
            let location = model.location(answering: message, in: pullRequestID)
        else { return nil }
        return { useAsComment(message.text, location) }
    }

    /// Puts the cursor into the input — again once laid out: the inspector may still be opening, and the diff's
    /// text view may take the keyboard back after its click.
    private func focusInput() {
        isInputFocused = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            isInputFocused = true
        }
    }

    private func send() {
        guard let id = pullRequestID else { return }
        Task { await model.send(for: id) }
    }
}

/// The round send button next to the question field (pure); ⌘↩ sends as well.
private struct SendButton: View {
    let isEnabled: Bool
    let send: () -> Void

    var body: some View {
        Button(action: send) {
            Image(systemName: "arrow.up")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(SylvraColor.brandPrimary.opacity(isEnabled ? 1 : 0.35), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .keyboardShortcut(.return, modifiers: .command)
        .help("Send (⌘↩)")
        .accessibilityLabel("Send")
    }
}

/// Replaces the send button while the agent answers (pure); ⌘. stops as well.
private struct StopButton: View {
    let stop: () -> Void

    var body: some View {
        Button(action: stop) {
            Image(systemName: "stop.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(SylvraColor.brandPrimary, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(".", modifiers: .command)
        .help("Stop the answer — the question goes back into the input (⌘.)")
        .accessibilityLabel("Stop")
    }
}

/// One chat bubble with markdown and clickable `path:line` references (pure).
struct ChatMessageView: View {
    let message: AIChatModel.Message
    var showCode: (() -> Void)?
    var useAsComment: (() -> Void)?
    @Environment(\.aiTextScale) private var textScale

    var body: some View {
        VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 4) {
            if let location = message.location, let showCode {
                Button(action: showCode) {
                    Label(
                        AIChatModel.CodeSnippet(location: location, text: "").label,
                        systemImage: "text.bubble")
                }
                .buttonStyle(.borderless)
                .aiFont(.caption, design: .monospaced)
                .help("Show the discussed code")
            }
            if message.role == .user {
                // The reviewer's question: a compact bubble on the right that only grows with its text.
                Text(Self.render(message.text, scale: textScale))
                    .aiFont(.callout)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(UserAccent.bubbleBackground, in: RoundedRectangle(cornerRadius: 14))
                    .userOutline(cornerRadius: 14)
                    .padding(.leading, 36)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                // AI answers (and errors) use the full width; answers carry the AI accent and Markdown blocks.
                Group {
                    if message.role == .assistant {
                        MarkdownView(text: message.text, style: .ai) { Self.render($0, scale: textScale) }
                    } else {
                        Text(Self.render(message.text, scale: textScale))
                            .aiFont(.callout)
                            .textSelection(.enabled)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(background, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    if message.role == .assistant {
                        RoundedRectangle(cornerRadius: 12).strokeBorder(AIAccent.outline.opacity(0.75))
                    }
                }
                .foregroundStyle(message.role == .error ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            }
            HStack(spacing: 8) {
                CopyButton(message.role == .user ? "Copy question" : "Copy answer") {
                    AIReviewClipboard.message(message)
                }
                if let useAsComment {
                    Button("Use as comment", systemImage: "text.bubble.badge.plus", action: useAsComment)
                        .buttonStyle(.borderless)
                        .aiFont(.caption)
                        .help(
                            "Draft a short, factual review comment from this answer — you edit it before posting")
                }
            }
        }
        .copyMenu { AIReviewClipboard.message(message) }
    }

    private var background: AnyShapeStyle {
        switch message.role {
        case .user: AnyShapeStyle(UserAccent.bubbleBackground)
        case .assistant: AnyShapeStyle(AIAccent.cardBackground)
        case .error: AnyShapeStyle(Color.red.opacity(0.08))
        }
    }

    static func render(_ text: String, scale: CGFloat = 1) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var result = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        let plain = String(result.characters)
        for reference in AIChatModel.codeReferences(in: plain) {
            let token = String(plain[reference.range])
            guard let range = result.range(of: token),
                let url = CodeReferenceURL.make(path: reference.path, line: reference.line)
            else { continue }
            result[range].link = url
            result[range].font = .system(
                size: (AIFontMetrics.pointSize(of: .callout) * scale).rounded(), design: .monospaced)
        }
        return result
    }
}

/// `sylvra-code://open?path=…&line=…` links used inside chat answers.
struct CodeReferenceURL {
    let path: String
    let line: Int

    init?(_ url: URL) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let path = items.first(where: { $0.name == "path" })?.value,
            let line = items.first(where: { $0.name == "line" })?.value.flatMap(Int.init)
        else { return nil }
        self.path = path
        self.line = line
    }

    static func make(path: String, line: Int) -> URL? {
        var components = URLComponents()
        components.scheme = "sylvra-code"
        components.host = "open"
        components.queryItems = [
            URLQueryItem(name: "path", value: path), URLQueryItem(name: "line", value: String(line)),
        ]
        return components.url
    }
}

/// Quick prompt buttons (pure).
private struct FlowPrompts: View {
    let prompts: [String]
    let select: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(prompts, id: \.self) { prompt in
                Button(prompt) { select(prompt) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }
}
