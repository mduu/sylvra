import Foundation
import Testing

@testable import FeatureTerminal

struct GhosttyScriptTests {
    /// The script's path goes to the AppleScript as an argument, never into its source.
    @Test func passesTheScriptAsAnArgument() {
        let script = URL(fileURLWithPath: "/tmp/it's \"x\".command")
        let arguments = GhosttyScript.arguments(script: script)
        #expect(arguments.last == script.path)
        #expect(arguments.dropLast().allSatisfy { !$0.contains("it's") })
        #expect(arguments.filter { $0 == "-e" }.count == GhosttyScript.source.count)
    }

    @Test func compiles() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "ghostty-\(UUID().uuidString).scpt")
        defer { try? FileManager.default.removeItem(at: file) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osacompile")
        process.arguments = ["-o", file.path] + GhosttyScript.source.flatMap { ["-e", $0] }
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }
}
