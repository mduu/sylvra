import Foundation
import LocalReview

/// `sylvra` — Sylvra's AI review for local changes (see `LocalReviewCommand.usage`).
/// Exit codes: 0 reviewed (findings or not), 1 the review failed, 2 wrong usage, 3 below the bar for posting the
/// rating (only with `--require-ready`).

/// Progress and errors go to standard error, the result to standard output (or `--output`).
@MainActor
func printError(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
}

let currentDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
let command: LocalReviewCommand
do {
    command = try LocalReviewCommand.parse(Array(CommandLine.arguments.dropFirst()), currentDirectory: currentDirectory)
} catch {
    printError("sylvra: \(error.localizedDescription)")
    exit(2)
}

switch command {
case .help:
    print(LocalReviewCommand.usage)
case .version:
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    print("sylvra \(version ?? LocalReviewVersion.fromAppBundle() ?? "dev")")
case .review(let options):
    do {
        let report = try await LocalReviewRunner().run(options) { line in
            if !options.isQuiet { printError(line) }
        }
        let text = try LocalReviewOutput.render(report, format: options.format)
        if let output = options.output {
            try Data(text.utf8).write(to: output, options: .atomic)
            if !options.isQuiet { printError("Wrote \(output.path)") }
        } else {
            print(text, terminator: "")
        }
        if let file = options.round, let round = report.round {
            try round.write(to: file)
            if !options.isQuiet { printError("Kept this review for the next round in \(file.path)") }
        }
        if let file = options.ratingComment {
            if let comment = LocalReviewOutput.ratingComment(report) {
                try Data(comment.utf8).write(to: file, options: .atomic)
                if !options.isQuiet { printError("Wrote the rating comment to \(file.path)") }
            } else {
                // No stale comment from an earlier review is left for the agent to post.
                try? FileManager.default.removeItem(at: file)
                if !options.isQuiet {
                    printError(
                        report.team?.ratingComment == .off
                            ? "No rating comment: the team turned it off for this repository" : "No rating to post")
                }
            }
        }
        if let readiness = report.readiness {
            if !options.isQuiet { printError(readiness.line) }
            if options.requiresReady, !readiness.isReady { exit(3) }
        }
    } catch {
        printError("sylvra: \(error.localizedDescription)")
        exit(1)
    }
}
