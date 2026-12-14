import DesignSystem
import SwiftUI

/// Files and repositories attached to the chat, above its input (pure): removable chips, the repository being
/// checked out, and what went wrong.
struct ChatAttachmentChips: View {
    let attachments: [ChatAttachment]
    var preparing: String?
    var error: String?
    var remove: (ChatAttachment.ID) -> Void = { _ in }
    var dismissError: () -> Void = {}

    var body: some View {
        if !attachments.isEmpty || preparing != nil || error != nil {
            VStack(alignment: .leading, spacing: 4) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(attachments) { attachment in
                        chip(attachment)
                    }
                    if let preparing {
                        HStack(spacing: 4) {
                            ProgressView().controlSize(.mini)
                            Text("Checking out \(preparing)…").lineLimit(1)
                        }
                        .aiFont(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.quaternary.opacity(0.4), in: Capsule())
                    }
                }
                if let error {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(SylvraColor.statusWarning)
                        Text(error).fixedSize(horizontal: false, vertical: true)
                        Button("Dismiss", systemImage: "xmark", action: dismissError)
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                    }
                    .aiFont(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func chip(_ attachment: ChatAttachment) -> some View {
        HStack(spacing: 4) {
            Image(systemName: attachment.kind == .repository ? "books.vertical" : "paperclip")
            Text(attachment.title).lineLimit(1).truncationMode(.middle)
            if let detail = attachment.detail {
                Text(detail).foregroundStyle(.secondary).lineLimit(1)
            }
            Button {
                remove(attachment.id)
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help("Remove from this chat")
        }
        .aiFont(.caption)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(SylvraColor.brandPrimary.opacity(0.14), in: Capsule())
        .help(
            attachment.kind == .repository
                ? "A read-only checkout of the default branch, kept while the chat uses it (Settings › Worktrees)"
                : "A copy for this chat; the agent reads it, nothing is uploaded to GitHub")
    }
}

/// The paperclip next to the chat's input (pure): attach files, or a repository as context.
struct ChatAttachButton: View {
    var canAttachRepository = true
    let attachFiles: () -> Void
    let addRepository: () -> Void

    var body: some View {
        Menu {
            Button("Attach Files…", systemImage: "doc", action: attachFiles)
            Button("Add Repository as Context…", systemImage: "books.vertical", action: addRepository)
                .disabled(!canAttachRepository)
        } label: {
            Image(systemName: "paperclip")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 26, height: 30)
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Attach files or a repository for the chat to read (or drop files here)")
        .accessibilityLabel("Attach")
    }
}

/// Which repository to give the chat (pure): `owner/name` or a GitHub link.
struct RepositoryContextPrompt: View {
    @Binding var text: String
    let add: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add a Repository as Context").font(.headline)
            Text(
                // swiftlint:disable:next line_length
                "Sylvra checks out its default branch read-only (in your clone if you have one, else a shallow clone) — also private ones you can read on GitHub."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            TextField("owner/name or GitHub link", text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit(add)
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Add", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(ChatAttachment.repositoryName(from: text) == nil)
            }
        }
        .padding(14)
        .frame(width: 340)
    }
}

#Preview("Chips") {
    ChatAttachmentChips(
        attachments: [
            ChatAttachment(
                kind: .file, title: "rounding-spec.pdf", url: URL(fileURLWithPath: "/tmp/a/rounding-spec.pdf")),
            ChatAttachment(
                kind: .repository, title: "acme/shared-kit", url: URL(fileURLWithPath: "/tmp/kit"),
                detail: "main at 4f2c9e1"),
        ],
        preparing: "acme/pdf-renderer", error: "big.mov is larger than 25 MB."
    )
    .frame(width: 360)
    .padding()
}

#Preview("Repository") {
    @Previewable @State var text = "acme/"
    RepositoryContextPrompt(text: $text, add: {}, cancel: {})
}
