import Foundation

/// How the AI writes what Sylvra shows (findings, summaries, chat answers, checks), in the user's AI language.
enum AIWritingStyle {
    /// Terms of the trade stay as developers say them: "Vertrag" for a contract reads like a legal document.
    static let termRule = """
        Keep the technical terms of software development in their usual English form, also in other languages; \
        do not translate them (for example contract, endpoint, schema, event, pull request, merge, commit, \
        branch, handler, outbox, retry, feature flag, deployment).
        """

    /// Plain, controlled language in the spirit of ASD-STE100 (Simplified Technical English), applied in any
    /// language, with the terms kept and code left alone.
    static func rules(language: String) -> String {
        """
        Write in \(language), in plain controlled language in the spirit of ASD-STE100 Simplified Technical \
        English (in other languages, apply its rules there): short sentences of at most about 20 words, one fact \
        or instruction per sentence, active voice, simple common words with one meaning each, no idioms. \
        \(termRule) Keep code, identifiers, file names and suggestions unchanged.
        """
    }
}
