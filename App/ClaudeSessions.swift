import FeatureTerminal
import Foundation
import Platform

/// Opens interactive Claude Code sessions with an opening prompt, in Sylvra's terminal panel or the external
/// terminal app. Whatever happens in the session, the user drives.
@MainActor
enum ClaudeSessions {
    /// - Parameter directory: where the session starts (prepared on demand, e.g. a worktree).
    static func open(
        prompt: String, title: String, external: Bool, terminal: TerminalModel,
        directory: @MainActor () async throws -> URL
    ) async {
        do {
            // Files of sessions that never started (Sylvra quit in between) go on the way.
            await ClaudeSessionCommand.removeLeftovers()
            // The prompt goes through a file Sylvra names: nothing from GitHub ends up in the command line.
            let file = FileManager.default.temporaryDirectory.appending(
                path: "sylvra-session-\(UUID().uuidString).txt")
            try prompt.write(to: file, atomically: true, encoding: .utf8)
            // Found where Sylvra's review agents find it: the session's shell may not have it on its `PATH`.
            let command = ClaudeSessionCommand.command(
                promptFile: file, claude: ExecutableLocator.locate("claude")?.path ?? "claude")
            let folder: URL
            do {
                folder = try await directory()
            } catch {
                try? FileManager.default.removeItem(at: file)
                throw error
            }
            guard external else {
                terminal.openTab(title: title, directory: folder, command: command, isClaude: true)
                return
            }
            // External terminals take no command, but they run a `.command` script.
            let script = file.deletingPathExtension().appendingPathExtension("command")
            try ClaudeSessionCommand.script(command: command, directory: folder).write(
                to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            await terminal.openInExternalTerminal(script)
        } catch {
            terminal.errorMessage = String(
                localized: "Could not open a Claude session: \(error.localizedDescription)")
        }
    }
}
