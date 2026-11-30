import AppKit
import Foundation
import OSLog
import Platform

/// Errors when opening an external terminal.
public enum ExternalTerminalError: LocalizedError, Equatable {
    case notInstalled(String)

    public var errorDescription: String? {
        switch self {
        case .notInstalled(let bundleIdentifier):
            String(localized: "No app with bundle identifier \(bundleIdentifier) is installed.")
        }
    }
}

/// Opens a folder in a terminal app via `NSWorkspace` (Terminal, iTerm2, Ghostty, Warp all accept folders), and
/// runs a `.command` script there.
public struct ExternalTerminalLauncher: ExternalTerminalOpening {
    private static let logger = SylvraLog.logger("ExternalTerminal")

    public init() {}

    public func open(_ directory: URL, bundleIdentifier: String) async throws {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            throw ExternalTerminalError.notInstalled(bundleIdentifier)
        }
        // Ghostty asks before it runs a script another app opened, every time; told by AppleScript to run it, it
        // doesn't (macOS asks once whether Sylvra may control Ghostty). Opening the file stays the fallback.
        if bundleIdentifier == GhosttyScript.bundleIdentifier, directory.pathExtension == "command",
            await Self.runInGhostty(directory)
        {
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        _ = try await NSWorkspace.shared.open([directory], withApplicationAt: app, configuration: configuration)
    }
}

extension ExternalTerminalLauncher {
    /// Whether Ghostty runs the script in a new window (`false`: no AppleScript support, or not allowed).
    private static func runInGhostty(_ script: URL) async -> Bool {
        do {
            let result = try await SystemProcessRunner().run(
                URL(fileURLWithPath: "/usr/bin/osascript"), arguments: GhosttyScript.arguments(script: script),
                workingDirectory: nil)
            guard result.exitCode == 0 else {
                logger.info("Ghostty did not run the script: \(result.standardError, privacy: .public)")
                return false
            }
            return true
        } catch {
            logger.info("Ghostty did not run the script: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}

/// The `osascript` call that runs a script in a new Ghostty window (pure). The script's path is an argument of
/// the AppleScript (`argv`), never part of its source.
enum GhosttyScript {
    static let bundleIdentifier = "com.mitchellh.ghostty"

    static let source = [
        "on run argv",
        "tell application id \"\(bundleIdentifier)\"",
        "set configuration to new surface configuration",
        "set command of configuration to item 1 of argv",
        "set wait after command of configuration to true",
        "new window with configuration configuration",
        "activate",
        "end tell",
        "end run",
    ]

    static func arguments(script: URL) -> [String] {
        source.flatMap { ["-e", $0] } + [script.path]
    }
}
