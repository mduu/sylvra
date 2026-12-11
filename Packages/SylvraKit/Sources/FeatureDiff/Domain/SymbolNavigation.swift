import Foundation
import SylvraCore

/// A place where a name occurs in the pull request's head: a line of a file.
public struct SymbolHit: Hashable, Sendable, Identifiable {
    public let path: String
    public let line: Int
    /// The line's code.
    public let text: String
    /// The line declares the name (rather than using it).
    public var isDeclaration = false

    public var id: String { "\(path):\(line)" }

    public init(path: String, line: Int, text: String, isDeclaration: Bool = false) {
        self.path = path
        self.line = line
        self.text = text
        self.isDeclaration = isDeclaration
    }
}

/// Finds a name in the whole repository at the pull request's head (whole words), e.g. with `git grep` in a
/// Sylvra-managed checkout. Sylvra decides itself which hits declare the name.
public protocol SymbolSearching: Sendable {
    func occurrences(of name: String, in pullRequest: PullRequestID, at headSHA: String?) async throws -> [SymbolHit]
}

/// Code navigation without an index (like GitHub's search-based navigation): the name under the pointer, and
/// whether a line declares it, from patterns common to the languages Sylvra highlights. No types: members of the
/// same name in different types are all found, and the reviewer picks.
public enum SymbolNavigation {
    /// The identifier at a column of a line (letters, digits, `_`, `$`; not starting with a digit), with its
    /// columns; `nil` on anything else (an operator, a keyword, a string's quotes).
    public static func identifier(in text: String, at column: Int) -> (name: String, columns: Range<Int>)? {
        let characters = Array(text)
        guard !characters.isEmpty else { return nil }
        // A click just after the last letter still means the word.
        var index = min(max(column, 0), characters.count - 1)
        if !isIdentifier(characters[index]), index > 0, isIdentifier(characters[index - 1]) { index -= 1 }
        guard isIdentifier(characters[index]) else { return nil }
        var start = index
        while start > 0, isIdentifier(characters[start - 1]) { start -= 1 }
        var end = index + 1
        while end < characters.count, isIdentifier(characters[end]) { end += 1 }
        let name = String(characters[start..<end])
        guard let first = name.first, !first.isNumber, !keywords.contains(name) else { return nil }
        return (name, start..<end)
    }

    private static func isIdentifier(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_" || character == "$"
    }

    /// Words that are never a symbol to look up.
    private static let keywords: Set<String> = [
        "func", "function", "def", "fn", "fun", "class", "struct", "enum", "interface", "protocol", "trait", "type",
        "let", "var", "val", "const", "static", "public", "private", "protected", "internal", "return", "if", "else",
        "for", "while", "switch", "case", "import", "using", "new", "self", "this", "true", "false", "nil", "null",
        "await", "async", "try", "throw", "throws", "in", "is", "as", "guard", "do", "catch", "where", "override",
    ]

    /// Keywords that introduce a declaration of the name that follows.
    private static let introducers = [
        "func", "function", "def", "fn", "fun", "class", "struct", "enum", "interface", "protocol", "trait", "type",
        "typealias", "record", "actor", "extension", "object", "let", "var", "val", "const", "static", "module",
        "namespace", "case", "macro", "init", "property", "event", "delegate",
    ]

    /// Modifiers in front of a member declared by its type (C#, Java, Kotlin, TypeScript).
    private static let modifiers = [
        "public", "private", "protected", "internal", "static", "override", "virtual", "abstract", "sealed", "async",
        "readonly", "final", "open", "fileprivate", "partial", "new", "extern", "unsafe", "required", "lateinit",
        "export", "default", "declare", "mutating", "nonisolated", "lazy", "weak", "unowned", "inline",
    ]

    /// Whether the line declares `name`: after a declaring keyword (`func total`, `class Invoice`,
    /// `let total`, `def total`, `fn total`, `type Total`), as a member declared by its type after modifiers
    /// (`public decimal Total {`, `private static int count =`), a method or function head at the start of a line
    /// (`total(items) {` in TypeScript, `func (s *Service) Total(` in Go), or a Python or Go assignment at the
    /// start of a line (`TOTAL = 3`, `total := 0`).
    public static func isDeclaration(of name: String, in line: String, path: String = "") -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let word = #"[A-Za-z_$][\w$.<>\[\],?]*"#
        let introducer = introducers.joined(separator: "|")
        let modifier = modifiers.joined(separator: "|")
        // Words that start a statement, not a type: `return total(x)` uses the name.
        let statements = "return|await|throw|new|else|yield|case|in|is|as|not|and|or|print|echo"
        let patterns = [
            // `func total`, `class Invoice<T>`, `case total(`, `let (a, total)` is left out on purpose (rare).
            #"\b(?:\#(introducer))\s+(?:\#(word)\s+)?\#(escaped)\b"#,
            // `public decimal Total {`, `private final List<Item> items;`, `static int count = 0`.
            #"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:\#(modifier))\s+)+\#(word)\s+\#(escaped)\s*(?:[({;=:]|$)"#,
            // `decimal Total { get; }`, `List<Item> Items(` — a type and the name at the start of a line.
            #"^\s*(?!(?:\#(statements))\b)\#(word)\s+\#(escaped)\s*(?:\{|\((?:[^)]*)\)\s*(?:\{|=>|$|throws|where))"#,
            // Go methods: `func (s *Service) Total(`.
            #"^\s*func\s*\([^)]*\)\s*\#(escaped)\s*[(\[]"#,
            // Python constants, Go short declarations: `TOTAL = 3`, `total := 0`.
            #"^\#(escaped)\s*(?::=|=(?!=))"#,
        ]
        var all = patterns
        if SyntaxHighlighter.Language(path: path) == .typescript {
            // A method in a class or object: `total(items: Item[]): number {` (in Swift, a call with a trailing
            // closure looks the same).
            all.append(#"^\s*(?:async\s+)?\#(escaped)\s*\([^)]*\)\s*(?::\s*[^={]+)?\{\s*$"#)
        }
        return all.contains { pattern in line.range(of: pattern, options: .regularExpression) != nil }
    }

    /// The hits with declarations marked, declarations first; within each, the clicked file first, then files of
    /// the pull request, then the rest by path and line. Lines in comments stay in (they may be all there is).
    public static func ranked(_ hits: [SymbolHit], name: String, from path: String?, changedPaths: Set<String>)
        -> [SymbolHit]
    {
        var seen = Set<String>()
        let marked = hits.compactMap { hit -> SymbolHit? in
            guard seen.insert(hit.id).inserted else { return nil }
            var hit = hit
            hit.isDeclaration = hit.isDeclaration || isDeclaration(of: name, in: hit.text, path: hit.path)
            return hit
        }
        func group(_ hit: SymbolHit) -> Int {
            (hit.isDeclaration ? 0 : 3) + (hit.path == path ? 0 : changedPaths.contains(hit.path) ? 1 : 2)
        }
        return marked.sorted { lhs, rhs in
            group(lhs) != group(rhs)
                ? group(lhs) < group(rhs) : lhs.path != rhs.path ? lhs.path < rhs.path : lhs.line < rhs.line
        }
    }

    /// Lines of `git grep -n` output (`path:line:text`, with `<rev>:` in front when searching a commit).
    public static func parseGrep(_ output: String, revision: String? = nil) -> [SymbolHit] {
        output.split(separator: "\n", omittingEmptySubsequences: true).compactMap { raw in
            var line = Substring(raw)
            if let revision, line.hasPrefix(revision + ":") { line = line.dropFirst(revision.count + 1) }
            let parts = line.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3, let number = Int(parts[1]) else { return nil }
            return SymbolHit(path: String(parts[0]), line: number, text: String(parts[2]))
        }
    }
}
