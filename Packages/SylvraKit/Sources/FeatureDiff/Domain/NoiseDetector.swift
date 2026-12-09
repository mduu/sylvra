import Foundation

/// Noise Sylvra recognizes on its own, without AI: hunks that only reformat, only touch imports, or only follow
/// a rename through that the pull request makes in several places.
enum NoiseDetector {
    /// One identifier replaced by another, reduced to what differs (`InvoiceDTO → InvoiceRecord`: `dto → record`).
    struct Rename: Hashable {
        let old: String
        let new: String
    }

    /// A rename counts as followed through when the pull request makes it this often, in more than one file; a
    /// single replaced name is as likely a change of logic (`a` → `b`).
    static let minimumRenameLines = 3
    static let minimumRenameFiles = 2

    /// Whitespace matters to these languages: reindenting changes what the code does.
    private static let indentationSensitive: Set<String> = [
        "py", "yaml", "yml", "haml", "pug", "slim", "coffee", "nim", "sass", "mk",
    ]

    /// Why a hunk is noise (`nil`: it isn't). `renames` are the pull request's frequent renames.
    static func reason(for hunk: Hunk, path: String, renames: Set<Rename>) -> String? {
        let removed = hunk.lines.filter { $0.kind == .removed }.map(\.text)
        let added = hunk.lines.filter { $0.kind == .added }.map(\.text)
        guard !removed.isEmpty || !added.isEmpty else { return nil }
        if isImportOnly(removed + added) { return String(localized: "Imports only") }
        if isWhitespaceOnly(removed: removed, added: added, path: path) {
            return String(localized: "Formatting only")
        }
        if let replaced = substitutions(removed: removed, added: added), let first = replaced.first,
            replaced.allSatisfy({ renames.contains(core(of: $0)) })
        {
            return String(localized: "Rename \(first.old) → \(first.new)")
        }
        return nil
    }

    /// Renames made often enough across the pull request to be followed through rather than a change of logic.
    static func frequentRenames(in files: [FileDiff]) -> Set<Rename> {
        var lines: [Rename: Int] = [:]
        var paths: [Rename: Set<String>] = [:]
        for file in files where !file.kind.isNoise {
            for hunk in file.hunks {
                let removed = hunk.lines.filter { $0.kind == .removed }.map(\.text)
                let added = hunk.lines.filter { $0.kind == .added }.map(\.text)
                for rename in substitutions(removed: removed, added: added) ?? [] {
                    let key = core(of: rename)
                    lines[key, default: 0] += 1
                    paths[key, default: []].insert(file.path)
                }
            }
        }
        return Set(
            lines.keys.filter { key in
                (lines[key] ?? 0) >= minimumRenameLines && (paths[key]?.count ?? 0) >= minimumRenameFiles
                    && max(key.old.count, key.new.count) >= 3
            })
    }

    // MARK: Kinds of noise

    static func isWhitespaceOnly(removed: [String], added: [String], path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        let ext = (name as NSString).pathExtension.lowercased()
        guard !indentationSensitive.contains(ext), name != "Makefile" else { return false }
        let squeeze: ([String]) -> String = { $0.joined().filter { !$0.isWhitespace } }
        return squeeze(removed) == squeeze(added)
    }

    static func isImportOnly(_ lines: [String]) -> Bool {
        let code = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return !code.isEmpty && code.allSatisfy(isImport)
    }

    private static func isImport(_ line: String) -> Bool {
        let attributes = ["@testable ", "@_exported ", "@preconcurrency ", "@_implementationOnly ", "public "]
        var line = line
        for attribute in attributes where line.hasPrefix(attribute) { line.removeFirst(attribute.count) }
        if line.hasPrefix("import ") || line.hasPrefix("#import ") || line.hasPrefix("#include ")
            || line.hasPrefix("@import ")
        {
            return true
        }
        if line.hasPrefix("from "), line.contains(" import ") { return true }
        // `using System.Linq;` and `use std::fmt;`, not `using (var x = …)` or an alias.
        if line.hasPrefix("using ") || line.hasPrefix("use ") {
            return line.hasSuffix(";") && !line.contains("(") && !line.contains("=")
        }
        return false
    }

    /// The identifiers replaced line by line when the removed and added lines differ only in them (`nil`: they
    /// differ otherwise, or not line by line).
    static func substitutions(removed: [String], added: [String]) -> [Rename]? {
        guard !removed.isEmpty, removed.count == added.count else { return nil }
        var result: [Rename] = []
        for (old, new) in zip(removed, added) {
            let before = tokens(old)
            let after = tokens(new)
            guard before.count == after.count else { return nil }
            for (lhs, rhs) in zip(before, after) where lhs != rhs {
                guard lhs.isIdentifier, rhs.isIdentifier else { return nil }
                result.append(Rename(old: lhs.text, new: rhs.text))
            }
        }
        return result.isEmpty ? nil : result
    }

    /// What differs between two names, without the common start and end, lowercased: `InvoiceDTO` and
    /// `invoiceDTO` renamed to `…Record` are the same rename.
    static func core(of rename: Rename) -> Rename {
        let old = Array(rename.old.lowercased())
        let new = Array(rename.new.lowercased())
        var start = 0
        while start < min(old.count, new.count), old[start] == new[start] { start += 1 }
        var end = 0
        while end < min(old.count, new.count) - start, old[old.count - 1 - end] == new[new.count - 1 - end] {
            end += 1
        }
        return Rename(
            old: String(old[start..<(old.count - end)]), new: String(new[start..<(new.count - end)]))
    }

    private struct Token: Equatable {
        let text: String
        let isIdentifier: Bool
    }

    /// Identifiers and what lies between them (whitespace dropped, so reformatting a renamed line still matches).
    private static func tokens(_ line: String) -> [Token] {
        var tokens: [Token] = []
        var current = ""
        var isIdentifier = false
        for character in line {
            if character.isWhitespace {
                if !current.isEmpty { tokens.append(Token(text: current, isIdentifier: isIdentifier)) }
                current = ""
                continue
            }
            let identifierCharacter = character.isLetter || character.isNumber || character == "_"
            if !current.isEmpty, identifierCharacter != isIdentifier {
                tokens.append(Token(text: current, isIdentifier: isIdentifier))
                current = ""
            }
            isIdentifier = identifierCharacter
            current.append(character)
        }
        if !current.isEmpty { tokens.append(Token(text: current, isIdentifier: isIdentifier)) }
        return tokens
    }
}
