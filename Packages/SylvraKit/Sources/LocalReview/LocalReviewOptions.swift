import FeatureAIReview
import Foundation

/// What `sylvra review` reviews and how: parsed from the command line, with Sylvra's AI review settings as
/// defaults.
public struct LocalReviewOptions: Equatable, Sendable {
    public enum Format: String, Sendable { case markdown, json }

    /// Repository to review (any folder inside it).
    public var directory: URL
    /// Branch or commit to compare with; `nil` finds the default branch (`origin/HEAD`, `main`, `master`).
    public var base: String?
    /// Only committed changes (`base...HEAD`); otherwise also uncommitted and untracked files.
    public var committedOnly = false
    public var title: String?
    public var description: String?
    /// Points the reviewers should pay particular attention to, on top of the usual review.
    public var hints: [String] = []
    /// Paths to review with extra care (globs, as `focus` in the team settings).
    public var focus: [String] = []
    /// After a review that found something severe, also say what to improve in the repository itself.
    public var derivesFollowUps = true
    public var format: Format = .markdown
    /// Writes the result to this file instead of standard output.
    public var output: URL?
    /// Also writes the rating comment for the pull request (Markdown) to this file, for the agent to post it when
    /// the user agrees.
    public var ratingComment: URL?
    /// Keeps this review for the next one in this file, and reads the previous one from it when it exists: the
    /// reviewers then know what was settled and which lines changed since.
    public var round: URL?
    /// What became of the previous round's findings (JSON: `[{"path","title","status":"done|dismissed"}]`).
    public var settle: URL?
    /// How good the change must be to post its rating (`nil`: the one in Sylvra's settings).
    public var bar: ReadinessBar?
    /// Exits with 3 when the change is below the bar (for scripts and hooks).
    public var requiresReady = false
    /// No progress on standard error.
    public var isQuiet = false
    /// Settings given on the command line (the rest comes from Sylvra's settings).
    public var models: [String]?
    /// One effort for every model.
    public var effort: String?
    /// Efforts per model (`--effort opus=high,fable=medium`).
    public var modelEfforts: [String: String] = [:]
    public var agents: Int?
    public var language: String?

    public init(directory: URL) {
        self.directory = directory
    }

    /// Sylvra's settings with the command line's overrides.
    public func settings(from defaults: ReviewSettings) -> ReviewSettings {
        var settings = defaults
        if let models, !models.isEmpty { settings.models = models }
        if let effort {
            settings.effort = effort
            settings.modelEfforts = [:]
        }
        settings.modelEfforts.merge(modelEfforts) { _, new in new }
        if let agents { settings.maxParallelAgents = agents }
        if let language { settings.agentLanguage = language }
        return settings
    }
}

/// The command line of the `sylvra` tool.
public enum LocalReviewCommand: Equatable, Sendable {
    case review(LocalReviewOptions)
    case help
    case version

    public enum ParseError: Error, Equatable, LocalizedError {
        case unknownCommand(String)
        case unknownOption(String)
        case missingValue(String)
        case invalidValue(option: String, value: String, expected: String)
        case requires(option: String, other: String)

        public var errorDescription: String? {
            switch self {
            case .unknownCommand(let command): "Unknown command '\(command)'. Try 'sylvra help'."
            case .unknownOption(let option): "Unknown option '\(option)'. Try 'sylvra help'."
            case .missingValue(let option): "\(option) needs a value."
            case .invalidValue(let option, let value, let expected):
                "\(option): '\(value)' is not valid (expected \(expected))."
            case .requires(let option, let other): "\(option) needs \(other) as well."
            }
        }
    }

    /// Parses the arguments after the executable's name.
    public static func parse(_ arguments: [String], currentDirectory: URL) throws -> LocalReviewCommand {
        guard let command = arguments.first else { return .help }
        switch command {
        case "help", "-h", "--help": return .help
        case "version", "--version": return .version
        case "review": return .review(try parseReview(Array(arguments.dropFirst()), currentDirectory))
        default: throw ParseError.unknownCommand(command)
        }
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private static func parseReview(_ arguments: [String], _ currentDirectory: URL) throws -> LocalReviewOptions {
        var options = LocalReviewOptions(directory: currentDirectory)
        var remaining = arguments[...]
        func value(for option: String) throws -> String {
            guard let value = remaining.popFirst(), !value.hasPrefix("--") else {
                throw ParseError.missingValue(option)
            }
            return value
        }
        while let argument = remaining.popFirst() {
            // `--option=value` and `--option value`.
            let parts = argument.split(separator: "=", maxSplits: 1).map(String.init)
            let option = parts[0]
            if parts.count == 2 { remaining.insert(parts[1], at: remaining.startIndex) }
            switch option {
            case "--base": options.base = try value(for: option)
            case "--committed": options.committedOnly = true
            case "--title": options.title = try value(for: option)
            case "--description": options.description = try value(for: option)
            case "--hint":
                let hint = try value(for: option).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !hint.isEmpty else {
                    throw ParseError.invalidValue(option: option, value: hint, expected: "a short text")
                }
                options.hints.append(hint)
            case "--focus":
                let path = try value(for: option).trimmingCharacters(in: .whitespaces)
                guard !path.isEmpty else {
                    throw ParseError.invalidValue(option: option, value: path, expected: "a path or glob")
                }
                options.focus.append(path)
            case "--directory", "-C":
                options.directory =
                    URL(
                        fileURLWithPath: try value(for: option), relativeTo: currentDirectory
                    ).standardizedFileURL
            case "--output", "-o":
                options.output =
                    URL(fileURLWithPath: try value(for: option), relativeTo: currentDirectory)
                    .standardizedFileURL
            case "--rating-comment":
                options.ratingComment =
                    URL(fileURLWithPath: try value(for: option), relativeTo: currentDirectory)
                    .standardizedFileURL
            case "--bar":
                let raw = try value(for: option).lowercased()
                guard let bar = ReadinessBar(rawValue: raw) else {
                    throw ParseError.invalidValue(
                        option: option, value: raw,
                        expected: ReadinessBar.allCases.map(\.rawValue).joined(separator: ", "))
                }
                options.bar = bar
            case "--require-ready": options.requiresReady = true
            case "--round":
                options.round =
                    URL(fileURLWithPath: try value(for: option), relativeTo: currentDirectory).standardizedFileURL
            case "--settle":
                options.settle =
                    URL(fileURLWithPath: try value(for: option), relativeTo: currentDirectory).standardizedFileURL
            case "--format":
                let raw = try value(for: option)
                guard let format = LocalReviewOptions.Format(rawValue: raw) else {
                    throw ParseError.invalidValue(option: option, value: raw, expected: "markdown or json")
                }
                options.format = format
            case "--json": options.format = .json
            case "--no-follow-ups": options.derivesFollowUps = false
            case "--quiet", "-q": options.isQuiet = true
            case "--models", "--model":
                let raw = try value(for: option)
                let models = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                    .filter { !$0.isEmpty }
                guard !models.isEmpty else {
                    throw ParseError.invalidValue(option: option, value: raw, expected: "e.g. opus,fable")
                }
                options.models = models
            case "--effort":
                let raw = try value(for: option).lowercased()
                try parseEffort(raw, option: option, into: &options)
            case "--agents":
                let raw = try value(for: option)
                guard let agents = Int(raw), (1...8).contains(agents) else {
                    throw ParseError.invalidValue(option: option, value: raw, expected: "1 to 8")
                }
                options.agents = agents
            case "--language": options.language = try value(for: option)
            default: throw ParseError.unknownOption(argument)
            }
        }
        if options.settle != nil, options.round == nil {
            throw ParseError.requires(option: "--settle", other: "--round <file>")
        }
        return options
    }

    public static let usage = """
        sylvra — Sylvra's AI review for local changes, from the terminal or a coding agent

        USAGE
          sylvra review [options]     Review the current branch: commits since it left the base branch, plus
                                      uncommitted and new (untracked) files
          sylvra help | version

        WHAT TO REVIEW
          --base <ref>                Branch or commit to compare with (default: origin/HEAD, main or master)
          --committed                 Only committed changes (base...HEAD)
          -C, --directory <path>      Repository to review (default: the current folder)
          --title <text>              What the change is about (default: the branch name)
          --description <text>        More context for the reviewers (default: the commit messages)
          --hint <text>               A point the reviewers should pay particular attention to, on top of the
                                      usual review; repeat for several (each gets an answer in the result)
          --focus <path>              A path or glob to review with extra care (e.g. "Billing/**"); repeat for
                                      several — as `focus` in the team settings, without the file
          --no-follow-ups             Skip the follow-ups: what to improve in the repository itself (a lint
                                      rule, a CI check, agent context) after a review that found something
                                      severe or when the repository has no agent configuration

        HOW (defaults: Sylvra's AI review settings)
          --models <a,b>              Models reviewing in parallel, merged into one result (e.g. opus,fable)
          --effort <level>            low, medium, high, xhigh or max; per model: opus=high,fable=medium
          --agents <n>                Parallel agents; large changes are split across them (1–8)
          --language <name>           Language of summaries and findings (e.g. German)

        OUTPUT
          --format markdown|json      Markdown for people and agents (default) or Sylvra's JSON result
          -o, --output <file>         Write the result to a file instead of standard output
          --rating-comment <file>     Also write the rating and knowledge as a pull request comment (Markdown)

        READY TO POST
          The result says whether the change meets the bar for posting its rating (default: Sylvra's setting,
          strict: overall good or better, slop none, no open critical or major findings, nor minor ones with high
          impact). Below it, keep working.
          --bar <level>               lenient, standard, strict or very-strict
          --require-ready             Exit with 3 when the change is below the bar

        ROUNDS (fixing and reviewing again)
          --round <file>              Keep this review in the file for the next one; when the file exists, the
                                      reviewers know the previous round: what was settled is not reported again,
                                      new small points on unchanged code need to be major or worse
          --settle <file>             What became of the previous round's findings, as JSON:
                                      [{"path": "a.swift", "title": "…", "status": "done" | "dismissed"}]
          -q, --quiet                 No progress on standard error

        The agents only read the repository (Read, Grep, Glob); nothing is changed, committed or posted (the rating
        comment is only written to a file).
        A review takes a few minutes, longer with several models.
        """
}

extension LocalReviewCommand {
    /// `high` for every model, or `opus=high,fable=medium` per model.
    fileprivate static func parseEffort(_ raw: String, option: String, into options: inout LocalReviewOptions) throws {
        let expected = AIReviewModel.efforts.joined(separator: ", ") + ", or per model: opus=high,fable=medium"
        guard raw.contains("=") else {
            guard AIReviewModel.efforts.contains(raw) else {
                throw LocalReviewCommand.ParseError.invalidValue(option: option, value: raw, expected: expected)
            }
            options.effort = raw
            return
        }
        for entry in raw.split(separator: ",") {
            let parts = entry.split(separator: "=").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty, AIReviewModel.efforts.contains(parts[1]) else {
                throw LocalReviewCommand.ParseError.invalidValue(option: option, value: raw, expected: expected)
            }
            options.modelEfforts[parts[0]] = parts[1]
        }
    }
}
