import Foundation

/// The small part of YAML that `.github/sylvra.yml` uses — top-level keys with a value, a list (`- item` lines,
/// indented or not, or `[a, b]`) or a nested block of keys, quoted or plain scalars, `#` comments. Multi-line
/// strings, anchors and flow maps are not supported: anything else is an error with its line, so a typo is
/// shown instead of silently ignored. No dependency for a few lines of settings.
enum MiniYAML {
    indirect enum Node: Equatable {
        case scalar(String)
        case list([String])
        case map([String: Node])
    }

    struct ParseError: Error, LocalizedError, Equatable {
        let line: Int
        let message: String
        var errorDescription: String? { "Line \(line): \(message)" }
    }

    private struct Line {
        let number: Int
        let indent: Int
        let text: String
    }

    static func parse(_ text: String) throws -> [String: Node] {
        // `\r\n` would count as two line breaks and shift the line numbers.
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n").enumerated().compactMap { index, raw -> Line? in
            let content = stripComment(raw)
            let trimmed = content.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, trimmed != "---" else { return nil }
            return Line(number: index + 1, indent: content.prefix { $0 == " " }.count, text: trimmed)
        }
        var index = 0
        return try block(lines, &index, indent: lines.first?.indent ?? 0)
    }

    /// Keys at one indentation, each with its value or the more indented block below it.
    private static func block(_ lines: [Line], _ index: inout Int, indent: Int) throws -> [String: Node] {
        var result: [String: Node] = [:]
        while index < lines.count, lines[index].indent >= indent {
            let line = lines[index]
            guard line.indent == indent else { throw ParseError(line: line.number, message: "unexpected indentation") }
            guard !line.text.hasPrefix("- "), line.text != "-" else {
                throw ParseError(line: line.number, message: "a list item needs a key above it")
            }
            guard let colon = keyColon(in: line.text) else {
                throw ParseError(line: line.number, message: "expected 'key: value'")
            }
            let key = unquote(String(line.text[..<colon]).trimmingCharacters(in: .whitespaces))
            let rest = String(line.text[line.text.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            guard result[key] == nil else { throw ParseError(line: line.number, message: "'\(key)' appears twice") }
            index += 1
            if !rest.isEmpty {
                result[key] = try inline(rest, line: line.number)
            } else if index < lines.count, lines[index].indent > indent {
                result[key] =
                    isItem(lines[index].text)
                    ? .list(try items(lines, &index, indent: lines[index].indent))
                    : .map(try block(lines, &index, indent: lines[index].indent))
            } else if index < lines.count, lines[index].indent == indent, isItem(lines[index].text) {
                // `key:` with its `- item` lines not indented — common YAML too.
                result[key] = .list(try items(lines, &index, indent: indent))
            } else {
                result[key] = .list([])
            }
        }
        return result
    }

    private static func items(_ lines: [Line], _ index: inout Int, indent: Int) throws -> [String] {
        var items: [String] = []
        while index < lines.count, lines[index].indent >= indent {
            let line = lines[index]
            guard line.indent == indent else { throw ParseError(line: line.number, message: "expected '- item'") }
            // The next key after a list that isn't indented.
            guard isItem(line.text) else { break }
            items.append(unquote(String(line.text.dropFirst()).trimmingCharacters(in: .whitespaces)))
            index += 1
        }
        return items
    }

    private static func isItem(_ text: String) -> Bool { text == "-" || text.hasPrefix("- ") }

    private static func inline(_ text: String, line: Int) throws -> Node {
        guard text.hasPrefix("[") else { return .scalar(unquote(text)) }
        guard text.hasSuffix("]") else { throw ParseError(line: line, message: "a list needs a closing ']'") }
        let inner = text.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
        guard !inner.isEmpty else { return .list([]) }
        return .list(splitOutsideQuotes(inner).map { unquote($0.trimmingCharacters(in: .whitespaces)) })
    }

    /// Splits at commas outside quotes: `"a, b", c` is two items.
    private static func splitOutsideQuotes(_ text: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var quote: Character?
        for character in text {
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "," {
                parts.append(current)
                current = ""
                continue
            }
            current.append(character)
        }
        parts.append(current)
        return parts
    }

    /// The colon ending the key, outside quotes and followed by a space or the end.
    private static func keyColon(in text: String) -> String.Index? {
        var quote: Character?
        for index in text.indices {
            let character = text[index]
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == ":" {
                let next = text.index(after: index)
                if next == text.endIndex || text[next] == " " { return index }
            }
        }
        return nil
    }

    /// Drops a `#` comment that starts the line or follows a space, outside quotes.
    private static func stripComment(_ line: String) -> String {
        var quote: Character?
        var previous: Character = " "
        for index in line.indices {
            let character = line[index]
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "#", previous == " " || previous == "\t" {
                return String(line[..<index])
            }
            previous = character
        }
        return line
    }

    private static func unquote(_ text: String) -> String {
        guard text.count >= 2, let first = text.first, first == "\"" || first == "'", text.last == first else {
            return text
        }
        return String(text.dropFirst().dropLast())
    }
}
