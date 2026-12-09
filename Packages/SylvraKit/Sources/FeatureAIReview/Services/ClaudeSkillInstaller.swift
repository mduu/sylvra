import Foundation

/// The Claude Code skills that let a local Claude Code session use Sylvra's AI review on its own changes through
/// the `sylvra` command line tool: `sylvra-review` (review, then the user decides) and `sylvra-fix` (fix and
/// review again until Sylvra is satisfied), in `~/.claude/skills/<name>/SKILL.md`. Written only when the user
/// installs them in the settings; installed, updated and removed together.
public struct ClaudeSkillInstaller: Sendable {
    public enum Status: Equatable, Sendable {
        case notInstalled
        case installed
        /// An older skill, or one for a Sylvra at another path (moved or another copy): reinstalling updates it.
        case outdated
    }

    public static let skillName = "sylvra-review"

    /// The `sylvra` tool inside the app bundle.
    public let commandLineTool: URL
    private let skillsDirectory: URL

    public init(
        commandLineTool: URL,
        skillsDirectory: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/skills")
    ) {
        self.commandLineTool = commandLineTool
        self.skillsDirectory = skillsDirectory
    }

    public var skillFile: URL { file(of: Self.skillName) }
    public var fixSkillFile: URL { file(of: Self.fixSkillName) }

    private func file(of name: String) -> URL { skillsDirectory.appending(path: "\(name)/SKILL.md") }

    /// Every skill this Sylvra installs, by name.
    public static func skills(commandLineTool path: String) -> [(name: String, text: String)] {
        [(skillName, skill(commandLineTool: path)), (fixSkillName, fixSkill(commandLineTool: path))]
    }

    /// Installed when every skill is as this Sylvra would write it; one missing or different (an older Sylvra,
    /// another copy) makes them outdated.
    public var status: Status {
        let skills = Self.skills(commandLineTool: commandLineTool.path)
        let installed = skills.map { try? String(contentsOf: file(of: $0.name), encoding: .utf8) }
        guard installed.contains(where: { $0 != nil }) else { return .notInstalled }
        return zip(skills, installed).allSatisfy { $0.text == $1 } ? .installed : .outdated
    }

    public func install() throws {
        for skill in Self.skills(commandLineTool: commandLineTool.path) {
            let file = file(of: skill.name)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(skill.text.utf8).write(to: file, options: .atomic)
        }
    }

    public func uninstall() throws {
        for skill in Self.skills(commandLineTool: commandLineTool.path) {
            let folder = file(of: skill.name).deletingLastPathComponent()
            guard FileManager.default.fileExists(atPath: folder.path) else { continue }
            try FileManager.default.removeItem(at: folder)
        }
    }
}
