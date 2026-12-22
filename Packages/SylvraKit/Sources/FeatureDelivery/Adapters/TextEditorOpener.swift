import AppKit
import Foundation

/// Opens a text in the system's default text editor: written to a `.txt` file in Sylvra's temporary folder
/// (overwritten next time), then opened like a double-click in the Finder would.
enum TextEditorOpener {
    static func open(_ text: String, named name: String) {
        Task.detached(priority: .userInitiated) {
            let folder = FileManager.default.temporaryDirectory.appending(
                path: "Sylvra Logs", directoryHint: .isDirectory)
            let url = folder.appending(path: fileName(name))
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try Data(text.utf8).write(to: url, options: .atomic)
            } catch {
                return
            }
            await MainActor.run { _ = NSWorkspace.shared.open(url) }
        }
    }

    /// A file name from a title: no path separators or colons, at most 80 characters, `.txt`.
    static func fileName(_ name: String) -> String {
        let cleaned = name.map { "/:\\".contains($0) ? "-" : $0 }
        let base = String(cleaned).trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)
        return (base.isEmpty ? "Log" : String(base)) + ".txt"
    }
}
