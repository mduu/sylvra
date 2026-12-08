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

    // swiftlint:disable function_body_length
    /// The skill: when to use the review, how to run it (in the background, it takes minutes), how to show its
    /// progress and how to treat its findings (suggestions to verify, not orders). One Markdown document;
    /// splitting it up would only make it harder to read.
    public static func skill(commandLineTool path: String) -> String {
        """
        ---
        name: \(skillName)
        description: Review the current branch's local changes (commits, uncommitted and new files) with \
        Sylvra's multi-model AI review — summary, merge verdict and risk, findings rated by impact and likelihood, \
        patterns, and follow-ups that improve the repository itself. \
        Use when the user asks for a Sylvra review, a multi-model review or a second opinion on their changes \
        before pushing or opening a pull request.
        ---

        # Sylvra review

        Sylvra runs several AI reviewers (one per model, large changes split across parallel agents), merges and \
        de-duplicates their findings, and rates each by severity, impact and likelihood. It reviews what the \
        current branch adds to its base branch, including uncommitted and new files. Its agents only read the \
        repository; nothing is changed, committed or posted.

        ## Run it

        Run from the repository with the Bash tool **in the background** (`run_in_background: true`) — a review \
        takes a few minutes, longer with several models. Write the result to a file, so the command's output \
        holds only the progress:

        ```bash
        "\(path)" review -o "${TMPDIR:-/tmp}/sylvra-review.md" \\
          --rating-comment "${TMPDIR:-/tmp}/sylvra-rating.md"
        ```

        `--rating-comment` also writes the rating and knowledge as a pull request comment, for the step \
        *Post the rating to the pull request* below (it posts nothing itself).

        ## Show the progress

        The command prints one short line per step, for example:

        ```
        Reviewing 12 file(s) against origin/main with opus + fable (effort high)…
        [1/4 · 1:12] ✓ Core · Opus
        … 1 of 4 agents done, 3 running · 1:31
        Done in 2:41: 7 findings (2 major, 5 minor), merge risk medium, acceptable
        ```

        - If you have a tool that streams a background command's output line by line (such as Monitor), follow \
        the review with it and pass each `[n/m …] ✓` or `✗` line on to the user as one short sentence \
        ("Opus is done, 1 of 4 agents"). Skip the `▸` and `…` lines unless the user asks; never more than one \
        line per update.
        - Otherwise don't poll: wait for the completion notification. If the user asks how far the review is, \
        read the last lines of the command's output and answer with them.
        - When it is done, read the result file and continue below.

        **Hints**: when the user names something the review should pay particular attention to ("achte auf …", \
        "check especially …"), pass each point as `--hint "…"` — short, one point per hint. The review still \
        covers everything; the hints get extra attention and an answer each. Add a hint of your own only for \
        something you are unsure about in a change you made, and tell the user which hints you passed. When the \
        user names parts of the code to look at closely ("schau dir Billing genau an"), pass each as \
        `--focus "<path or glob>"` (e.g. `--focus "Billing/**"`) — the same as `focus` in the team settings.

        ```bash
        "\(path)" review -o "${TMPDIR:-/tmp}/sylvra-review.md" --hint "thread safety of the cache" \
          --hint "the migration must stay backwards compatible"
        ```

        Options (only when the user asks for them; the defaults are the user's Sylvra settings):

        - `--base <branch>` — compare with another branch (default: `origin/HEAD`, `main` or `master`)
        - `--committed` — only committed changes, without work in progress
        - `--models opus,fable` · `--effort low|medium|high|xhigh|max` · `--agents <1–8>` · `--language <name>`
        - `--title "…"` / `--description "…"` — what the change is about, if the branch name and commits don't \
        say it
        - `--json` — Sylvra's structured result instead of Markdown; `-o <file>` writes it to a file
        - `--bar lenient|standard|strict|very-strict` — another bar for *Ready to post* than the user's setting

        Without `-o` the result (Markdown) goes to standard output; progress always goes to standard error. Exit \
        code 1 means the review failed (for example Claude Code isn't signed in); show the message. \
        `"\(path)" help` lists everything.

        ## Use the result

        Always start the answer with the **classification** of the change, in this form, then the **knowledge** \
        block, then the rest. The result file has the values: *Mergeability* (overall), *Merge risk*, \
        *Signs of unreviewed code (slop)* and *Worth remembering* (knowledge) with its takeaways, each marked \
        `[domain]` or `[technical]` (in JSON: `mergeability`, `risk`, `slop`, `knowledge`).

        ```markdown
        ## Sylvra review · 🟢 Good

        | | Indicator | Rating | Why |
        |---|---|---|---|
        | 🟢 | **Overall** | Good | the main reason, a few words |
        | 🟠 | **Risk** | Medium | the main reason |
        | 🟢 | **Slop** | None | — or the main sign |
        | 💡 | **Knowledge** | Notable | what it is about, a few words |

        > One or two sentences: what the change does (the review's summary, shortened).

        **Ready to post**: ✅ meets the strict bar — or ⛔ not yet: 2 major findings, slop some
        ```

        The last line comes from the section *Ready to post* of the result (in JSON: `readiness`).

        Colors, the same as in Sylvra's app — one emoji per row, never leave a row out (a missing value: ⚪ and \
        *not rated*):

        - **Overall**: ⭐ Excellent · 🟢 Good · 🟠 Acceptable · 🔴 Not mergeable (the heading repeats it)
        - **Risk**: 🟢 Low · 🟠 Medium · 🔴 High
        - **Slop**: 🟢 None · 🟠 Some · 🔴 Many (many: say that sending it back to the author is an option)
        - **Knowledge**: 💡 Notable · 🔹 Minor · ⚪ None (routine)

        Then the **knowledge** — what the user should learn from this change, so never shorten or skip the \
        takeaways; group them by kind, each one a full sentence:

        ```markdown
        ### 💡 Worth remembering

        **🏛️ Domain** — business rules, logic, terms
        - Invoices of the export are rounded per line, not per total.

        **⚙️ Technical** — architecture, patterns, data model, interfaces
        - The export streams rows instead of loading the whole result.
        ```

        Leave out a kind without takeaways; takeaways without a kind go in a plain list. With knowledge *None*, \
        write one line instead: "Nothing to remember: a routine change."

        Then:

        1. The other reasons for the overall rating and the risk, if the table's *Why* doesn't cover them, and \
        the signs of unreviewed code with their places (if any). Then what the reviewers say about each hint \
        (section *Reviewer hints*, if you passed any), then the findings, most severe first — short, with a \
        severity emoji (🔴 critical, 🟠 major, 🟡 minor, ⚪ nit); a minor marked *important by its impact* \
        comes right after the majors with ⚠️ — it counts for the bar like a major.
        2. The findings are suggestions from AI reviewers. Check each one against the code before you act on it, \
        and say which you agree with and which not, and why.
        3. Don't change code because of the review unless the user asks. When asked to fix, fix only the findings \
        you verified, then offer to review again.

        **Team settings**: when the repository has `.github/sylvra.yml`, the result starts with the section \
        *Team settings* (its bar is a minimum, its hints and paths to look at closely went to the reviewers, \
        ignored paths weren't reviewed). Mention it in one line; if it lists *Couldn't read*, say so — the \
        team may want to fix the file. Its reference: https://github.com/mduu/sylvra/blob/main/docs/team-settings.md

        ## Ready to post — or keep working

        The user posts the rating for the human reviewers only once the change is good enough: the section \
        *Ready to post* of the result says whether it meets their bar (set in Sylvra; strict: overall good or \
        better, slop none, no open critical or major findings, nor minor ones with high impact).

        **⛔ Not yet**: don't offer to post. Say in one line what keeps the change below the bar, then offer to \
        work on exactly that: the verified findings that block it and the signs of slop. Ask before changing \
        code, as above. After the fixes, run the review again with the same command, and repeat until it meets \
        the bar or the user stops. When the user decides to keep something a reviewer flagged, pass that \
        decision on the next run, so the reviewers weigh it instead of reporting it again: \
        `--hint "Decided: <finding title> stays as it is, because <the user's reason>"`. Post below the bar \
        only when the user explicitly asks for it after hearing what is missing.

        **✅ Ready**: check whether the branch has an open pull request on GitHub: \
        `gh pr view --json number,url,state` (skip this without a word if `gh` isn't there, there is no open \
        pull request, or the review wrote no `sylvra-rating.md`). If there is one, ask the user once: \
        "Post the rating and knowledge as a comment on pull request #<number>?" — never post without their yes; \
        the comment is visible to everyone with access to the repository. If the review included uncommitted \
        or unpushed changes, say so: the pull request doesn't have them yet, and the comment names the reviewed \
        commit only when nothing uncommitted was part of the review — committing and pushing first, then \
        reviewing again, gives the reviewers a rating of exactly what they see.

        When the user agrees, update Sylvra's earlier rating comment instead of adding another one (the same as \
        the app does):

        ```bash
        export SYLVRA_ME=$(gh api user --jq .login)
        id=$(gh api "repos/{owner}/{repo}/issues/<number>/comments" --paginate \\
          --jq '.[] | select(.user.login == env.SYLVRA_ME and (.body | contains("\(AIReviewRatingComment.marker)"))) | .id' \\
          | tail -1)
        if [ -n "$id" ]; then
          gh api -X PATCH "repos/{owner}/{repo}/issues/comments/$id" -F body=@"${TMPDIR:-/tmp}/sylvra-rating.md"
        else
          gh pr comment <number> --body-file "${TMPDIR:-/tmp}/sylvra-rating.md"
        fi
        ```

        Post the file as it is (don't rewrite it), then give the user the link to the comment.

        ## Follow-ups

        The section *Follow-ups for the repository* (in JSON: `followUps`) is not about this change: each \
        follow-up improves the repository itself so the same weakness doesn't come back (a lint rule, a check in \
        CI, a test helper, a note in the agent guidelines). Keep them apart from the findings: never fold one into \
        the current change on your own.

        After the findings, list the follow-ups — title, kind (*Gate*, *Foundation*, …) and complexity, one line \
        each — and offer the user what can be done with each, matching what you have here. The complexity is how \
        complex the follow-up is for a coding agent to build (*low*: one focused change in one pass; *medium*: \
        several files, a new check to wire in, or code the check flags; *high*: a new tool, many existing \
        violations, or decisions the team must make first) — never present it as a person's working time.

        - **Build it as its own pull request**: a new branch in a separate git worktree off the default branch \
        (`git worktree add`), never in the current working copy; make the small change, run what it adds, and \
        open the pull request (`gh pr create`) only when the user says so.
        - **GitHub issue**: `gh issue create` with the follow-up's title and its section as the body.
        - **Jira ticket**, or a ticket in another tracker, if you have a tool for it (an MCP server, a CLI).
        - **Keep it for later**: as a prompt for a coding agent, or a note.
        - **Skip it.**

        Ask which follow-ups to act on and how — one question for all of them, with your recommendation. Create \
        nothing (no worktree, issue, ticket or pull request) without the user's answer, and show the title and \
        text of an issue or ticket before you send it.
        """
    }
    // swiftlint:enable function_body_length
}
