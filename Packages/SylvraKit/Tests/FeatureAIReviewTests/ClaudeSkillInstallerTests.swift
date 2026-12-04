import Foundation
import Testing

@testable import FeatureAIReview

/// The Claude Code skill points at the `sylvra` tool of this Sylvra and tells the agent how to use the review.
struct ClaudeSkillInstallerTests {
    private func installer(tool: String = "/Applications/Sylvra.app/Contents/Helpers/sylvra", in skills: URL)
        -> ClaudeSkillInstaller
    {
        ClaudeSkillInstaller(commandLineTool: URL(fileURLWithPath: tool), skillsDirectory: skills)
    }

    private func skillsDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "Skills-\(UUID().uuidString)")
    }

    @Test func installsReinstallsAndRemoves() throws {
        let skills = skillsDirectory()
        let installer = installer(in: skills)
        #expect(installer.status == .notInstalled)
        try installer.install()
        #expect(installer.status == .installed)
        #expect(installer.skillFile.path.hasSuffix("sylvra-review/SKILL.md"))
        // Another copy of Sylvra (moved app): the skill still points at the old one until reinstalled.
        let moved = self.installer(tool: "/Users/me/Apps/Sylvra.app/Contents/Helpers/sylvra", in: skills)
        #expect(moved.status == .outdated)
        try moved.install()
        #expect(moved.status == .installed)
        try moved.uninstall()
        #expect(moved.status == .notInstalled)
    }

    @Test func theSkillRunsTheToolInTheBackgroundAndVerifiesFindings() {
        let skill = ClaudeSkillInstaller.skill(commandLineTool: "/Applications/Sylvra.app/Contents/Helpers/sylvra")
        #expect(skill.hasPrefix("---\nname: sylvra-review\ndescription: "))
        #expect(skill.contains("\"/Applications/Sylvra.app/Contents/Helpers/sylvra\" review -o "))
        #expect(skill.contains("## Show the progress"))
        #expect(skill.contains("--hint \"thread safety of the cache\""))
        #expect(skill.contains("run_in_background"))
        #expect(skill.contains("Check each one against the code before you act on it"))
    }

    /// Follow-ups are recognised as such and turned into actions the user picks: nothing is created unasked.
    @Test func theSkillOffersActionsForFollowUps() {
        let skill = ClaudeSkillInstaller.skill(commandLineTool: "/usr/local/bin/sylvra")
        #expect(skill.contains("## Follow-ups"))
        #expect(skill.contains("*Follow-ups for the repository*"))
        for action in ["git worktree add", "gh issue create", "Jira ticket", "Skip it"] {
            #expect(skill.contains(action))
        }
        #expect(skill.contains("Create nothing (no worktree, issue, ticket or pull request) without the user's answer"))
    }

    /// Every answer starts with the four indicators in color and the knowledge to learn, grouped by kind.
    @Test func theSkillClassifiesTheChangeAndShowsItsKnowledge() {
        let skill = ClaudeSkillInstaller.skill(commandLineTool: "/usr/local/bin/sylvra")
        for row in ["**Overall**", "**Risk**", "**Slop**", "**Knowledge**"] {
            #expect(skill.contains("| \(row) |"))
        }
        #expect(skill.contains("🔴 Not mergeable"))
        #expect(skill.contains("### 💡 Worth remembering"))
        #expect(skill.contains("never shorten or skip the takeaways"))
    }
}
