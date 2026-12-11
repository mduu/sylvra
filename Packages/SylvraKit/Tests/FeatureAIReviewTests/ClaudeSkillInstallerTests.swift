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

/// The skill offers to post the rating to the branch's pull request, only on the user's yes.
struct ClaudeSkillRatingCommentTests {
    @Test func theSkillAsksBeforePostingTheRatingAndUpdatesAnEarlierOne() throws {
        let skill = ClaudeSkillInstaller.skill(commandLineTool: "/usr/local/bin/sylvra")
        #expect(skill.contains("--rating-comment \"$rating\""))
        #expect(skill.contains("sylvra-rating-$(basename"))
        #expect(skill.contains("## Post the rating later"))
        #expect(skill.contains("Asking for it is their yes"))
        #expect(skill.contains("## Ready to post — or keep working"))
        #expect(skill.contains("**⛔ Not yet**: don't offer to post."))
        #expect(skill.contains("run the review again with the same command"))
        #expect(skill.contains("--hint \"Decided: <finding title>"))
        #expect(skill.contains("never post without their yes"))
        #expect(skill.contains("contains(\"\(AIReviewRatingComment.marker)\")"))
        #expect(skill.contains("gh pr comment <number> --body-file"))
        // A shell line continuation, not two lines joined by the Swift string.
        #expect(skill.contains("--paginate \\\n"))
        // The rendered shell snippet must parse.
        let posting = try #require(skill.range(of: "update Sylvra's earlier rating comment"))
        let start = try #require(
            skill.range(of: "rating=\"${TMPDIR:-/tmp}/sylvra-rating-", range: posting.upperBound..<skill.endIndex))
        let end = try #require(skill.range(of: "fi\n", range: start.upperBound..<skill.endIndex))
        let script = String(skill[start.lowerBound..<end.upperBound])
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-n", "-c", script]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }
}

/// The fix loop: review, fix what keeps the change below the bar, review again — never committing or posting.
struct ClaudeFixSkillTests {
    @Test func installsAlongTheReviewSkillAndUpdatesWhenMissing() throws {
        let skills = FileManager.default.temporaryDirectory.appending(path: "Skills-\(UUID().uuidString)")
        let installer = ClaudeSkillInstaller(
            commandLineTool: URL(fileURLWithPath: "/Applications/Sylvra.app/Contents/Helpers/sylvra"),
            skillsDirectory: skills)
        try installer.install()
        #expect(installer.fixSkillFile.path.hasSuffix("sylvra-fix/SKILL.md"))
        #expect(FileManager.default.fileExists(atPath: installer.fixSkillFile.path))
        // Installed by an older Sylvra (only the review skill): out of date until updated.
        try FileManager.default.removeItem(at: installer.fixSkillFile)
        #expect(installer.status == .outdated)
        try installer.uninstall()
        #expect(installer.status == .notInstalled)
    }

    @Test func theLoopFixesTheBlockersAndKeepsRounds() throws {
        let skill = ClaudeSkillInstaller.fixSkill(commandLineTool: "/usr/local/bin/sylvra")
        #expect(skill.hasPrefix("---\nname: sylvra-fix\ndescription: "))
        #expect(skill.contains("at most 3"))
        #expect(
            skill.contains(
                "\"/usr/local/bin/sylvra\" review -o \"${TMPDIR:-/tmp}/sylvra-review.md\" --round \"$round\" "
                    + "--rating-comment \"$rating\"\n"))
        #expect(skill.contains("*Post the rating later*"))
        #expect(skill.contains("--settle \"${TMPDIR:-/tmp}/sylvra-settle.json\""))
        #expect(skill.contains("every **critical** and **major** finding"))
        #expect(skill.contains("every **sign of slop**"))
        #expect(skill.contains("**comments**, in the lines this change adds"))
        #expect(skill.contains("the other **minor** findings only when the user or the team asked for all"))
        #expect(skill.contains("else from the repository's team settings"))
        #expect(skill.contains("Never commit, push, stash or post anything"))
        #expect(skill.contains("**no progress**"))
        // The decisions example is the JSON `--settle` reads.
        let start = try #require(skill.range(of: "```json\n"))
        let end = try #require(skill.range(of: "\n```", range: start.upperBound..<skill.endIndex))
        let decisions = try JSONDecoder().decode(
            [Decision].self, from: Data(skill[start.upperBound..<end.lowerBound].utf8))
        #expect(decisions.map(\.status) == ["done", "dismissed"])
    }

    private struct Decision: Decodable {
        let path: String
        let title: String
        let status: String
    }
}
