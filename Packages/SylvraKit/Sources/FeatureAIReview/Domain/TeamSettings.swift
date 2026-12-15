import Foundation

/// What a team sets for Sylvra in its repository (`.github/sylvra.yml`), the same for everyone reviewing there:
/// the bar, how the fix loop works, hints, paths to skip or to look at closely, the rating comment and the
/// review's language. Personal choices (models, effort, agents) stay in each user's settings. Documented in
/// `docs/team-settings.md`.
public struct TeamSettings: Hashable, Sendable, Codable {
    public static let path = ".github/sylvra.yml"
    public static let documentation = URL(string: "https://github.com/mduu/sylvra/blob/main/docs/team-settings.md")

    /// Which minor findings the fix loop works on.
    public enum Minors: String, Hashable, Sendable, Codable, CaseIterable {
        case none, important, all
    }

    /// Whether the rating is posted to pull requests.
    public enum RatingCommentMode: String, Hashable, Sendable, Codable, CaseIterable {
        /// Never offered.
        case off
        /// Always asked, never posted automatically.
        case ask
        /// Posted automatically on the author's own pull requests that meet the bar.
        case autoOwn = "auto-own"
    }

    /// The team's minimum bar: a stricter personal one still applies.
    public var bar: ReadinessBar?
    public var fixMaxRounds: Int?
    public var fixMinors: Minors?
    /// Points every review pays particular attention to.
    public var hints: [String] = []
    /// Paths not reviewed (globs: `*` within a folder, `**` across folders).
    public var ignore: [String] = []
    /// Paths the reviewers look at with extra care.
    public var focus: [String] = []
    /// Paths of published contracts other systems rely on (API specs, event schemas, a client package): a
    /// contract changed there is external, and breaking it is a major finding.
    public var published: [String] = []
    public var ratingComment: RatingCommentMode?
    /// Language of the review's text (summary, findings, rating comment) for everyone.
    public var language: String?
    /// What couldn't be read: unknown keys, invalid values (shown, never fatal).
    public var problems: [String] = []

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case bar, fixMaxRounds, fixMinors, hints, ignore, focus, published, ratingComment, language, problems
    }

    /// Settings cached with a review before a key existed still load (the lists are read as empty).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bar = try container.decodeIfPresent(ReadinessBar.self, forKey: .bar)
        fixMaxRounds = try container.decodeIfPresent(Int.self, forKey: .fixMaxRounds)
        fixMinors = try container.decodeIfPresent(Minors.self, forKey: .fixMinors)
        hints = try container.decodeIfPresent([String].self, forKey: .hints) ?? []
        ignore = try container.decodeIfPresent([String].self, forKey: .ignore) ?? []
        focus = try container.decodeIfPresent([String].self, forKey: .focus) ?? []
        published = try container.decodeIfPresent([String].self, forKey: .published) ?? []
        ratingComment = try container.decodeIfPresent(RatingCommentMode.self, forKey: .ratingComment)
        language = try container.decodeIfPresent(String.self, forKey: .language)
        problems = try container.decodeIfPresent([String].self, forKey: .problems) ?? []
    }

    public enum Failure: Error, LocalizedError {
        /// `ignore` leaves none of the changed files to review.
        case everythingIgnored

        public var errorDescription: String? {
            String(localized: "Every changed file is ignored by \(TeamSettings.path): nothing to review.")
        }
    }

    /// The settings in `directory` (a checkout), or `nil` when the repository has none.
    public static func load(in directory: URL) -> TeamSettings? {
        guard let text = try? String(contentsOf: directory.appending(path: path), encoding: .utf8) else { return nil }
        return parse(text)
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    public static func parse(_ text: String) -> TeamSettings {
        var settings = TeamSettings()
        let document: [String: MiniYAML.Node]
        do {
            document = try MiniYAML.parse(text)
        } catch {
            settings.problems.append(error.localizedDescription)
            return settings
        }
        func scalar(_ node: MiniYAML.Node?, _ key: String) -> String? {
            guard let node else { return nil }
            guard case .scalar(let value) = node else {
                settings.problems.append("\(key): expected a single value")
                return nil
            }
            return value
        }
        func list(_ node: MiniYAML.Node?, _ key: String) -> [String] {
            switch node {
            case nil: return []
            case .list(let items): return items
            case .scalar(let value): return [value]
            case .map: settings.problems.append("\(key): expected a list"); return []
            }
        }
        func choice<T: RawRepresentable & CaseIterable>(_ raw: String?, _ key: String) -> T?
        where T.RawValue == String {
            guard let raw else { return nil }
            guard let value = T(rawValue: raw.lowercased()) else {
                settings.problems.append(
                    "\(key): '\(raw)' is not one of " + T.allCases.map(\.rawValue).joined(separator: ", "))
                return nil
            }
            return value
        }
        for (key, node) in document {
            switch key {
            case "bar": settings.bar = choice(scalar(node, key), key)
            case "hints": settings.hints = list(node, key)
            case "ignore": settings.ignore = list(node, key)
            case "focus": settings.focus = list(node, key)
            case "published": settings.published = list(node, key)
            case "language": settings.language = scalar(node, key)
            case "fix":
                guard case .map(let fix) = node else {
                    settings.problems.append("fix: expected maxRounds and minors")
                    continue
                }
                for (fixKey, value) in fix {
                    switch fixKey {
                    case "maxRounds":
                        if let raw = scalar(value, "fix.maxRounds") {
                            if let rounds = Int(raw), (1...10).contains(rounds) {
                                settings.fixMaxRounds = rounds
                            } else {
                                settings.problems.append("fix.maxRounds: '\(raw)' is not a number from 1 to 10")
                            }
                        }
                    case "minors": settings.fixMinors = choice(scalar(value, "fix.minors"), "fix.minors")
                    default: settings.problems.append("fix.\(fixKey): unknown setting")
                    }
                }
            case "ratingComment":
                guard case .map(let comment) = node else {
                    settings.problems.append("ratingComment: expected mode")
                    continue
                }
                for (commentKey, value) in comment {
                    if commentKey == "mode" {
                        settings.ratingComment = choice(scalar(value, "ratingComment.mode"), "ratingComment.mode")
                    } else {
                        settings.problems.append("ratingComment.\(commentKey): unknown setting")
                    }
                }
            default: settings.problems.append("\(key): unknown setting")
            }
        }
        settings.problems.sort()
        return settings
    }

    /// Whether a changed file is left out of the review.
    public func ignores(_ path: String) -> Bool {
        ignore.contains { Glob.matches($0, path) }
    }

    /// The bar that applies: the stricter of the user's and the team's.
    public func bar(personal: ReadinessBar) -> ReadinessBar {
        max(personal, bar ?? personal)
    }

    /// The review as the team wants it: ignored paths left out, the team's hints and language.
    public func apply(to input: inout ReviewEngine.Input) {
        input.files.removeAll { ignores($0.path) }
        // A hint the user gave too isn't asked twice.
        input.hints += reviewHints.filter { !input.hints.contains($0) }
        input.settings = applied(to: input.settings)
        input.publishedPaths = published
    }

    /// The user's review settings with the team's language.
    public func applied(to settings: ReviewSettings) -> ReviewSettings {
        var settings = settings
        if let language { settings.agentLanguage = language }
        return settings
    }

    /// Hints for the reviewers: the team's, and the paths to look at closely.
    public var reviewHints: [String] {
        hints + [Self.focusHint(focus, byTeam: true)].compactMap { $0 }
    }

    /// The hint that asks for extra care in some paths (`nil`: none given).
    public static func focusHint(_ paths: [String], byTeam: Bool = false) -> String? {
        guard !paths.isEmpty else { return nil }
        return (byTeam ? "The team marks these paths as sensitive" : "The author asks for extra care in these paths")
            + "; review changes there with extra care: " + paths.joined(separator: ", ")
    }

    /// The settings that apply, one short line each (for the command line tool and the app).
    public var summary: [String] {
        var lines: [String] = []
        if let bar { lines.append("Bar: at least \(bar.label.lowercased())") }
        if fixMaxRounds != nil || fixMinors != nil {
            var fix: [String] = []
            if let fixMaxRounds { fix.append("at most \(fixMaxRounds) rounds") }
            if let fixMinors { fix.append("minors \(fixMinors.rawValue)") }
            lines.append("Fix loop: " + fix.joined(separator: ", "))
        }
        if !hints.isEmpty { lines.append("Hints: " + hints.joined(separator: " · ")) }
        if !ignore.isEmpty { lines.append("Not reviewed: " + ignore.joined(separator: ", ")) }
        if !focus.isEmpty { lines.append("Extra care: " + focus.joined(separator: ", ")) }
        if !published.isEmpty { lines.append("Published contracts: " + published.joined(separator: ", ")) }
        if let ratingComment { lines.append("Rating comment: \(ratingComment.rawValue)") }
        if let language { lines.append("Language: \(language)") }
        return lines
    }

    /// A starting point for a repository's file, with the user's current bar and language.
    public static func template(bar: ReadinessBar, language: String) -> String {
        """
        # Sylvra team settings — the same for everyone reviewing this repository.
        # Reference: https://github.com/mduu/sylvra/blob/main/docs/team-settings.md

        # Minimum bar before a change's rating is posted: lenient | standard | strict | very-strict
        bar: \(bar.rawValue)

        # The fix loop (Claude Code skill sylvra-fix)
        fix:
          maxRounds: 3
          minors: important   # none | important | all

        # Points every review pays particular attention to
        hints: []

        # Paths not reviewed (generated code, snapshots, vendored code)
        ignore: []

        # Paths reviewed with extra care
        focus: []

        # Paths of published contracts other systems rely on (API specs, event schemas, client packages)
        published: []

        # The rating comment on pull requests: off | ask | auto-own
        ratingComment:
          mode: ask

        # Language of the review's text (summary, findings, rating comment)
        language: \(language)
        """ + "\n"
    }
}

extension ReadinessBar: Comparable {
    var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
}

/// Path globs: `*` and `?` within a folder, `**` across folders; a pattern without `/` matches a file name
/// anywhere.
enum Glob {
    static func matches(_ pattern: String, _ path: String) -> Bool {
        var pattern = pattern.hasPrefix("/") ? String(pattern.dropFirst()) : pattern
        // `Generated/` means everything in it.
        if pattern.hasSuffix("/") { pattern += "**" }
        let anchored = pattern.contains("/") ? pattern : "**/" + pattern
        guard let regex = try? Regex("^" + expression(for: anchored) + "$") else { return false }
        return path.wholeMatch(of: regex) != nil
    }

    private static func expression(for pattern: String) -> String {
        var result = ""
        var characters = Array(pattern)[...]
        while let character = characters.popFirst() {
            switch character {
            case "*":
                if characters.first == "*" {
                    characters.removeFirst()
                    // `**/` also matches no folder at all.
                    if characters.first == "/" {
                        characters.removeFirst()
                        result += "(?:.*/)?"
                    } else {
                        result += ".*"
                    }
                } else {
                    result += "[^/]*"
                }
            case "?": result += "[^/]"
            default: result += NSRegularExpression.escapedPattern(for: String(character))
            }
        }
        return result
    }
}
