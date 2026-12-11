import Foundation

extension ClaudeSkillInstaller {
    public static let fixSkillName = "sylvra-fix"

    // swiftlint:disable function_body_length
    /// The fix loop: review, fix what keeps the change below the user's bar (verified critical and major findings,
    /// slop, needless comments), review again with the previous round known — until Sylvra is satisfied, a
    /// maximum of rounds, or no progress. Changes stay uncommitted for the user to look at.
    public static func fixSkill(commandLineTool path: String) -> String {
        """
        ---
        name: \(fixSkillName)
        description: Work on the current branch's changes until Sylvra's AI review is satisfied — review, fix \
        the verified critical and major findings (and minors with high impact), the signs of slop and needless \
        comments, review again — up to \
        3 rounds by default. Use when the user asks to fix Sylvra's findings automatically, to loop Sylvra \
        reviews and fixes, or to get the branch ready for review.
        ---

        # Sylvra fix loop

        The user asked you to work on their change until Sylvra's review meets their bar (*Ready to post*, set in \
        Sylvra; strict: overall good or better, slop none, no open critical or major findings, nor minor ones \
        with high impact). This is their \
        go-ahead to change code for the findings below — unlike the `sylvra-review` skill, don't ask before each \
        fix. Never commit, push, stash or post anything: the changes stay in the working copy for the user to \
        look at. Change only what the work list below asks for; no refactoring beyond it, no follow-ups.

        From the request, else from the repository's team settings (section *Team settings* of the result, from \
        `.github/sylvra.yml`: *Fix loop*), else the defaults:
        - **Rounds**: at most 3, unless the user or the team names another number ("max. 5 Runden").
        - **Minors**: only those important by their impact (`important`), unless the user or the team asks for \
        none or all ("auch alle Minors", `minors: all`). Nits never.
        - **Hints**: points the user wants checked go to every round as `--hint "…"`; parts of the code to look at \
        closely as `--focus "<path or glob>"`.

        ## Each round

        **1. Review** with the Bash tool **in the background** (`run_in_background: true`; it takes minutes). \
        Before the first round start fresh:

        ```bash
        round="${TMPDIR:-/tmp}/sylvra-round-$(basename "$(git rev-parse --show-toplevel)").json"
        rm -f "$round" "${TMPDIR:-/tmp}/sylvra-settle.json"
        ```

        Every round (from the second on, add `--settle "${TMPDIR:-/tmp}/sylvra-settle.json"`):

        ```bash
        round="${TMPDIR:-/tmp}/sylvra-round-$(basename "$(git rev-parse --show-toplevel)").json"
        rating="${TMPDIR:-/tmp}/sylvra-rating-$(basename "$(git rev-parse --show-toplevel)").md"
        "\(path)" review -o "${TMPDIR:-/tmp}/sylvra-review.md" --round "$round" --rating-comment "$rating"
        ```

        `--round` keeps each review for the next one: the reviewers then know what you fixed and what you \
        decided against, don't report it again, and hold back new small points on code that didn't change. \
        Pass progress on as one short line per finished agent at most, as the `sylvra-review` skill describes; \
        when the review is done, read the result file.

        **2. Done?** If the section *Ready to post* says ✅, stop and report (below).

        **3. Work list** — check each point against the code first; reviewers can be wrong:
        - every **critical** and **major** finding, and every **minor marked important by its impact** (*Severity: \
        minor (important by its impact)*: high impact at medium or high likelihood, or medium impact at high \
        likelihood): fix it if it holds; otherwise decide against it, with a one-sentence reason;
        - every **sign of slop** (section *Signs of unreviewed code*);
        - **comments**, in the lines this change adds or modifies, whether or not a reviewer named them: remove \
        comments that restate the code, outdated or wrong ones, doc comments longer than what they explain, \
        leftover TODO and debug notes. Keep comments that say why (a non-obvious decision, a constraint, a \
        workaround) and those the repository's conventions ask for (read its AGENTS.md or CLAUDE.md first, \
        e.g. doc comments on public API);
        - the other **minor** findings only when the user or the team asked for all.

        **4. Fix and check.** Make the fixes, then run the repository's checks (build, tests, lint — what its \
        AGENTS.md, CLAUDE.md or README say). A check that fails because of your fixes must pass before the next \
        round.

        **5. Decisions for the next round** in `${TMPDIR:-/tmp}/sylvra-settle.json`, with `path` and `title` \
        exactly as in the result — `done` for what you fixed, `dismissed` for what you decided against:

        ```json
        [
          {"path": "Sources/Billing/Invoice.swift", "title": "Rounding per line is lost", "status": "done"},
          {"path": "Sources/Billing/Export.swift", "title": "Name too generic", "status": "dismissed"}
        ]
        ```

        For each dismissed one, also pass the reason to the next round: \
        `--hint "Decided: <title> stays as it is, because <reason>"`.

        **6. Tell the user** in one line, then review again: "Round 2 of 3: fixed 2 major findings and 1 sign \
        of slop, removed 5 comments; kept 1 (reason). Reviewing again…"

        ## When to stop

        - ✅ the change meets the bar;
        - the last round is done;
        - **no progress**: a blocking finding you fixed is open again (same file and title), or a round brings \
        a new critical finding — stop rather than guess, and say where it is stuck;
        - a fix needs a decision only the user can make (behavior of the product, a public interface, a larger \
        redesign): stop and ask.

        ## Report

        1. The classification of the last round, as the `sylvra-review` skill shows it (the table of the four \
        indicators with their emoji, then *Worth remembering*, compact), and its *Ready to post* line.
        2. Per round, one line: what you fixed, and what you decided against and why.
        3. What is still open: below the bar, why; the number of minor findings left (if any).
        4. The changes are not committed: suggest looking at them (`git diff`) and committing.
        5. Meets the bar and the branch has an open pull request: offer to post the rating as the \
        `sylvra-review` skill describes in *Ready to post — or keep working* \
        (`~/.claude/skills/\(skillName)/SKILL.md`) — only on the user's yes. The rating names the reviewed \
        commit only without uncommitted changes: after committing and pushing, one more review gives the \
        reviewers a rating of exactly what they see. Below the bar, or when the user wants to wait: they can \
        have the last round's rating posted later (*Post the rating later* in the same skill).
        """
    }
    // swiftlint:enable function_body_length
}
