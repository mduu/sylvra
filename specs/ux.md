# Sylvra — UX

## 1. Design intent

**A quiet place for focused work — and reviews that are fun again.**

The interface steps back so the code and its essence come forward. Sylvra should feel beautiful and practical every single day, not only on first launch. Every design decision is checked against one question: *does this make reviewing lighter and more enjoyable?*

- **Calm**: generous spacing, restrained color, no visual noise.
- **Clarity**: every screen answers one question first ("What changed?", "Where is the risk?", "What did the AI find?", "What patterns are used or missed?").
- **Precision**: crisp typography, monospaced code, exact alignment in diffs.
- **Wow where it matters**: the diff view is the showpiece (§6).
- **Alive, not busy**: micro-animations that explain state changes (§3).
- **Native**: follows Apple's Human Interface Guidelines (§2).

## 2. Apple HIG and deviations

Sylvra follows the **Human Interface Guidelines** by default: sidebar / content / inspector layout, toolbar, menus and keyboard shortcuts, system materials (Liquid Glass), SF Symbols, standard controls, Settings window, notifications.

We deviate **only with a clearly documented reason**. Every deviation is listed here:

| Deviation | Why |
|---|---|
| Custom-rendered diff view instead of standard text views | Core differentiator: performance on huge diffs, gradient AI highlights, connector ribbons and animations are impossible with standard controls. |
| Brand colors (violet / gold) beyond the system accent color | Recognizability and the calm, premium mood derived from the app icon. The user's system accent color is still respected for standard controls (selection, focus rings) where possible; the diff's code selection is outlined in brand violet so it reads on the code surface and matches the AI accents. |
| Multi-hue AI gradient | AI-generated content must be instantly recognizable and never confused with human content. |
| Review shortcuts with modifiers (`⌘]`, `⌥⌘↓`, `⌥⌘V`) instead of single letters (`]`, `J`, `V`) | Single-letter menu shortcuts would fire while typing in the comment composer and the chat. |
| *Compact* layout: inbox and pull request share one column with a `‹ Inbox` back button (drill-down) instead of a sidebar | On a laptop the diff needs the width, and while reviewing the other PRs should stay out of sight; the inbox is one click away and the same pattern already opens a repository inside the inbox. |
| Own *About Sylvra* window instead of the standard About panel | The standard panel's plain credits text fell far behind the rest of the app; the window keeps its content (name, version, copyright, credits) and adds the license texts of bundled open-source software. |
| Overlay scroll bars unless System Settings says "Always" (`ScrollerPreference`, this launch only) | With a mouse, "Automatically" shows legacy scroll bars that take width; they came and went with content height and window focus, so column content got narrower and wider and truncated text jumped. |

## 3. Visual language

### 3.1 Color system (derived from the app icon)

Hex values are sRGB approximations of the Display P3 values used in `App/AppIcon.icon`. Code: `DesignSystem/SylvraColor`; system accent color: `App/Assets.xcassets/AccentColor` (`#6C48C6` light, `#7E62DC` dark: darker than `brandPrimary` so white text on a selected row keeps 4.5:1).

| Token | Role | Light | Dark | Icon source |
|---|---|---|---|---|
| `brandPrimary` | Primary brand color: key actions, active states, brand surfaces | `#6C48C6` Sylvra Violet | `#B39AF2` Lavender | Leaf gradient (deep / mid) |
| `brandSecondary` | Secondary surfaces, selected rows, subtle fills, charts | `#B39AF2` Lavender | `#4B2A8A` Royal Violet | Leaf mid / background top |
| `brandTint` | Very light tints, hover backgrounds, empty states | `#EADFFF` Lavender Mist | `#2D1857` Deep Violet | Leaf highlight / dark background top |
| `accentGold` | Accent: focus of attention — selected finding border, primary call to action highlight, "new" markers | `#E2B44F` Gold | `#F7DC86` Light Gold | Veins |
| `accentGoldSoft` | Gold glow, specular highlights in animations | `#FFF1BF` Champagne | `#FFF1BF` Champagne | Vein tip |
| `canvasDeep` | Brand backgrounds (splash, empty states, onboarding), dark window tint | `#170A33` Aubergine | `#0B051A` Night Violet | Icon background bottom (light / dark) |

Rules:

- **Neutrals** (window, text, separators) come from the system semantic colors; the brand colors are used sparingly on top.
- **Gold is precious**: at most one gold-accented element in focus at a time.
- **Diff colors** are *not* brand colors: low-saturation green/red backgrounds, stronger tint only for intra-line changes. A color-blind-safe alternative (blue/orange) is available in settings.
- **Severity colors** are muted, never neon.
- **AI accent**: a subtle multi-hue gradient (violet → indigo → teal), reserved **exclusively** for AI-generated content.
- **User accent** (`UserAccent`, `userAccentStart` `#2BB673` / `#5ED89A` → `userAccentEnd` `#17A2B8` / `#4CC9D9`): green → turquoise, for what the user writes. Together with the AI accent it shows at a glance who said what, everywhere: AI output (chat answers, findings, summaries) gets a thin border in the AI gradient (`aiOutline`), the user's own text — chat questions and every field they write content into (chat input, comments, replies, review summary, merge message, feedback, monitoring notes) — a thin border in the user gradient (`userOutline`, `userInputField`; a little stronger while focused). Search and filter fields stay plain system fields.
- All tokens live in `DesignSystem` (asset catalog color sets with light/dark variants). Feature code never uses hardcoded colors.

### 3.2 Appearance

- **Auto / Light / Dark**: follows the system appearance by default; can be overridden in settings.
- Both appearances are designed with equal care; the dark appearance is not just "inverted".

### 3.3 Typography and iconography

- SF Pro for UI, SF Mono (configurable) for code. Clear hierarchy, few sizes.
- SF Symbols, consistent weight.
- Whatever opens in another app (GitHub in the browser, a file in the IDE, a session in the external terminal, a log in the text editor) uses one symbol: `arrow.up.forward.app`. Arrows apart (`arrow.up.left.and.arrow.down.right`) would mean a larger view inside Sylvra.
- **Avatars**: user avatars from GitHub wherever a person appears (inbox rows, PR header, commits, reviewers, comments), circular, with initials as fallback.

### 3.4 Motion and micro-animations

Animations are used where they **help to understand** what happens — never as decoration. Short, spring-based, interruptible; respect "Reduce Motion".

**Nothing loops for long.** An endless animation (a turning ring, a pulse, a shimmer) redraws the window up to 120 times a second on a ProMotion display for as long as it runs; the WindowServer pays for it, the whole Mac slows down. While something runs for minutes or longer (an AI review, a chat answer, a CI job, a followed delivery), its state shows in symbol and colour, a clock counting seconds, or at most a spinner stepping a few times a second (the toolbar's activity indicator and the chat's thinking ring, 8 steps a second). One-off transitions stay.

Examples:

- Selecting a folder in the change map: the treemap tile zooms smoothly into the file list.
- Expanding hidden context in the diff: lines unfold from the separator.
- A new AI finding appears: its gradient highlight fades in on the code, the gutter marker pops gently.
- Marking a file as viewed: the checkmark draws itself, the review progress bar advances.
- Resolving a thread: it collapses into a slim "resolved" line.
- AI review running: the activity indicator's gold arc steps round.
- Copying a SHA: a brief "Copied" morph of the button.

## 4. Window layout

A three-column `NavigationSplitView` plus an optional inspector and a bottom terminal panel.

Toolbar (like Fork: the pull request in the middle, buttons split by purpose):
`[Sidebar] [⟳] [Changes ▾] [Commits ▾] [▥|☰]   ( repo · #1234 · Title / head → base · 1 of 2 approvals · 1 check failing )   [Open in ▾] [>_ ▾] [◎ usage] [✦ ▾] [Submit review 1]  [activity] [layout ▾] [AI panel]`

- **Left — what you see**: sidebar, refresh, which changes (scope, commit by commit) and how (side by side / inline).
- **Middle — what it is about**: a glass box with gently rounded corners. Its width grows in steps with the window (400 / 560 / 720 / 880 pt from 0 / 1760 / 2000 / 2300 pt window width, 40 pt hysteresis) and stays constant within a step, so AppKit never sees it change during a layout pass. Repository and number chips open GitHub; the title is one line; the status line shows head → base, the approvals (jumps to the Overview tab) and the checks (jumps to the Checks tab). Empty box space drags and zooms the window.
- **Right — what you do**: open in IDE, terminal, AI review and *Submit review* as the one prominent button, then the window controls (background activity, window layout, AI panel).

The repository and `#1234` in the middle box are chip buttons (light rounded background, no underline) that open the repository and the pull request on GitHub. Double-clicking empty title bar or toolbar space zooms or minimizes the window as set in System Settings, also where SwiftUI's toolbar background would swallow the click.

```mermaid
flowchart LR
    subgraph Inbox["Inbox (sidebar)"]
        direction TB
        i1["Requested from me"] ~~~ i2["My teams"] ~~~ i3["Watched"] ~~~ i4["Involved"] ~~~ i5["My PRs"]
    end
    subgraph Essence["PR (content column)"]
        direction TB
        e0["Header: title, author, refs, merge + CI state"] ~~~ e1["Tabs: Overview · Commits · Checks · Conversation"] ~~~ e2["Change map + patterns"] ~~~ e3["Files by namespace"]
    end
    subgraph Diff
        direction TB
        d1["Sticky file header"] ~~~ d2["Hunks + AI highlights"] ~~~ d3["Comments + finding cards"]
    end
    subgraph Inspector
        direction TB
        n1["Findings"] ~~~ n2["Patterns"] ~~~ n4["Follow-ups"] ~~~ n3["Chat"]
    end
    Terminal["Terminal panel (tabs, toggle)"]
    Inbox -- "select PR" --> Essence -- "select file / folder / commit" --> Diff <-- "jump to finding" --> Inspector
    Diff ~~~ Terminal
```

- **Sidebar (Inbox)** — which PRs need my attention.
- **PR column** — everything about the PR and where it changed.
- **Diff** — the code.
- **Inspector** — AI findings, patterns, follow-ups for the repository (§9.1), chat, as tabs that look and narrow like the pull request column's (symbol, name, count badge — findings, patterns, derived follow-ups, chats with messages; the shared `SectionTabBar`). Its header (run status) and tabs stay fixed; only the tab content scrolls. After a run the header shows when it ran and *Run again*; the result remembers the head commit it saw, and when the pull request got new commits since, an orange hint ("New commits since this review") offers *Run again* prominently (the toolbar button's help says so too). A new run loads the current diff.
  - **Rating comment**: after a review the header asks whether to post its rating to the pull request — one GitHub comment (`AIReviewRatingComment`), quick to take in: the heading with the overall rating and the reviewed commit (short SHA, so reviewers see whether it is still current), the four indicators as an emoji table (overall, risk, slop, knowledge), the summary, then *Worth remembering* compactly — one line per takeaway marked 🏛️ domain or ⚙️ technical, left out for a routine change — and the reasons for overall, risk and slop folded (`<details>` *Why these ratings*); marked as an AI suggestion. *Post* / *Not now*; the offer says whether the review meets the user's bar (*Meets your strict bar* or *Below your strict bar:* and what is missing). On the user's own pull requests a checkbox *Always post on my own pull requests* (Settings › AI review › *Rating comment* turns it off again). With that on, the rating is posted after each review of an own pull request that meets the bar without asking; below it, it is only offered; on anyone else's pull request it always asks. A later review updates the same comment (found by a hidden marker) instead of adding one. After *Not now* a quiet *Post Rating to Pull Request* stays in the header; once posted, a link to the comment.
  - **Ready to post** (Settings › AI review › *Rating comment*): how good a change must be before its rating goes to the human reviewers; below it the author keeps working. *Lenient* (overall acceptable or better, slop some or less, no open critical findings), *Standard* (good or better, slop some or less, no open critical or major), **Strict** (default: good or better, slop none, no open critical or major, nor minors important by their impact), *Very strict* (excellent, slop none, no open critical, major or minor, nor nits with medium impact at medium likelihood or more). Findings marked done or dismissed don't count. Risk is no part of the bar: it says how carefully to review and doesn't go down by working on. The `sylvra` tool and the Claude Code skills use the same bar. A repository's team settings (`.github/sylvra.yml`, read from the pull request's base branch) may set a stricter minimum; the offer then says *Meets the team's strict bar* / *Below the team's strict bar: …* (whole sentences per case, for translation). Their `ratingComment.mode` changes the offer: `off` — no offer and no *Post Rating to Pull Request*; `ask` — the offer stays, but without *Always post on my own pull requests*, and nothing is posted automatically even with that setting on.
  - **Team settings** (Settings › AI review): one line on what `.github/sylvra.yml` is, *Documentation* (opens `docs/team-settings.md` on GitHub) and *Create for a Repository…*: a sheet with the repository (text field and *Choose* menu of the inbox's repositories), the suggested file in a monospaced editor (problems shown below it as one types, in the warning color; *Open Pull Request* disabled while there are any), then progress, *Pull request opened* with *Open on GitHub*, or the error (an existing file: its link). Problems in a repository's file show in the inspector's warning line after a review.
- **Window layouts** — toolbar menu on the left next to the diff layout (column-diagram symbol of the active layout, with a chevron) and ⌃⌘0–4: *Automatic* (compact below 1700 pt window width, wide otherwise; decided from the remembered window size or the screen before the window is measured, so a laptop doesn't start wide and switch), *Wide* (all columns side by side), *Compact* (laptops: one column + diff — a two-column split view without an inbox sidebar; the inbox and the pull request share that column like a navigation stack — the inbox is the top level, picking a PR opens it in its place, `‹ Inbox` at the top left or ⌘0 goes back, so the other PRs stay out of sight while reviewing; the AI inspector floats on the right and a click into the diff puts it away (it covers much of the right half of a side-by-side diff on a laptop); picking a finding — in the panel, with ✦ in the diff or with next/previous finding — closes it too and shows the finding's card in the diff, and comment composers, threads and finding cards in the diff keep clear of it so their text and buttons stay visible — as far as they stay at least 420 pt wide; in a narrow side-by-side half they keep that width and run underneath the panel instead of being squeezed), *Focus* (pull request, diff and AI sidebar — three columns without an inbox column: a two-column split view like *Compact*, the inbox floats in over the content on demand with ⌘0 or its handle, so it can never be shown twice; as it has no toolbar there, its refresh button sits next to its search field), *Two windows* (for two screens: inbox and pull request in the main window, diff, AI and terminal in a second "Sylvra Review" window, which lists the changed files in a toolbar popover; both always show the same pull request, single-key shortcuts act on the review window).
- **Remembered per screen setup** — the window layout, the column widths (inbox, pull request, AI inspector) and the frames of the main and review windows are saved per combination of connected screens (e.g. laptop only, 34", 49", two 27"; by screen name and size, not arrangement). When the screens change, Sylvra waits until they are stable and restores that setup's layout; nothing is saved while macOS rearranges the windows. Only widths the reviewer drags are saved: not while the window is placed at launch or restored, resized (the split view squeezes the columns, often to their minimum) or rearranged, and never by demo launches. A new setup starts with the last column widths and keeps the current layout. Settings, the diagnostic log and other windows keep AppKit's frame memory.
- **Panel handles** — the inbox and the AI panel collapse and expand with a small tab on their edge, the same in every layout (no toolbar buttons; *Compact* has no inbox handle, see above): both sit inside their panel while it is open — the inbox handle on the inbox's right edge (docked or floating), the AI handle on the panel's left edge — and on the edge of the neighbouring column while it is closed: the inbox handle on the left edge of the pull request column, the AI handle on the right edge of the diff. At rest a quiet sliver (white in light mode, a lighter violet in dark mode so it stands out from the dark surfaces) with a light brand edge and a chevron pointing where the panel will move; on hover it pulls out and takes the brand tint. The handle of a closed inbox is filled with the brand violet at rest, so the way back to the other PRs is easy to find. ⌘0 toggles the inbox, ⌥⌘I or `i` the AI panel.
- **Terminal panel** — bottom panel, toggle with ⌃\`. Opens 400 pt high (Claude Code drops its extra status lines, e.g. for a running subagent, in a short terminal); the height dragged to is kept. The ↗ button in its header opens the tab's folder in the external terminal app; its arrow lists the installed ones (Terminal, iTerm2, Ghostty, Warp) to switch, *Other Terminal App…* opens the settings for any other app by bundle identifier. Made for Claude Code: 10,000 lines of scrollback; the kitty keyboard protocol (⇧⏎ is a new line); both ⌥ keys type the layout's characters (`~ @ [ ] { } |` on Swiss and German keyboards, dead keys included) while ⌥ with arrows, Backspace and Enter is Meta (word jumps, ⌥⏎); *Use left Option key as Meta* in the settings makes the left one Meta; ⌘F searches the terminal while it has the focus; plain URLs are clickable. ⌘V with an image (a screenshot) and no text, or a drop of files or an image, types the path (images are written to a temporary folder first, removed after a day) — Claude Code reads it as an image. A tab out of view whose program rings the bell (Claude Code waiting) gets a gold dot; in the background Sylvra also posts a notification (*Terminal tabs waiting for you*, can be turned off). ANSI colors come from `TerminalPalette`, tuned for the violet background. Claude sessions (opened by Sylvra or titled so by Claude Code) are remembered with their folder: after a restart their tab shows *This Claude session ended when Sylvra quit* with *Continue* (`claude --continue` in that folder) and *Close*. Shells start without the variables of a Claude Code or tmux session Sylvra was started from. Claude sessions start `claude` by its path (as the review agents find it): the panel's shell reads no `.zshrc`. In the external terminal a session runs as a `.command` script; Ghostty gets it by AppleScript (a new window), since it asks before every script another app opens — macOS asks once whether Sylvra may control Ghostty; refused, or an older Ghostty, the script is opened as a file.
- **Commands panel** — shares the bottom panel (⌥⌘K, or *Commands* in the terminal header): every GitHub request (GraphQL operation or REST path, variables, status, duration, JSON preview) and every command (git, gh, agent CLIs) of the session, newest first, filterable, failures in red. In memory only; tokens never appear, diffs, file contents and agent output only as their size.

Columns are collapsible. *Focus mode* (⌃⌘F) hides sidebar and PR column for maximum diff space.

### 4.1 View naming (implementation)

Screens follow the container / presentational split described in `architecture.md` §3.3: `InboxScreen`, `PullRequestScreen`, `DiffScreen`, `SettingsScreen`; regions as `FindingsInspector`, `TerminalPanel`, `SubmitReviewSheet`; pure building blocks as `*View`, `*Row`, `*Badge`.

## 5. Inbox (sidebar)

**Sections** (collapsible, with count):

1. *Requested from me* — direct review requests.
2. *My teams* — team review requests and CODEOWNERS matches (most reviews are not assigned personally).
3. *Watched* — open PRs in watched repositories / paths.
4. *Involved* — mentioned, commented, previously reviewed.
5. *My PRs* — my own open PRs.
6. *Recently closed* — last 7 days.

**Inbox and repositories** (like Mail: what needs me, then where I work):

- The *inbox sections* above group pull requests by *why* they concern the user (review requested, team, involved, mine).
- Each row shows the head branch below the repository line (monospaced, shortened in the middle). The symbol before it says where the branch is on this Mac, in the user's own clone: a tree for a worktree of the clone, a laptop for the clone itself (both in the accent colour), else the plain branch symbol; the tooltip names the path. Read with `git worktree list` from the clone each time the inbox or the browsed repository loads; Sylvra's own worktrees don't count, nor does a branch of a fork (a local branch of the same name is another one), nor a worktree whose folder is gone. Where a repository's clone is, is looked up at most every 15 minutes.
- Below them, **Repositories** lists the repositories the user added (6–8 typically), each with its number of open pull requests. Clicking one replaces the sidebar content with *all* open pull requests of that repository, grouped into *Waiting for you*, *Yours* and *Open*, and below them *Recently closed*: what was closed or merged in that repository in the last 7 days, by anyone (folds; not while searching or listing another state); `‹ Inbox` or Esc goes back. The search field then searches on GitHub (debounced), and pages load while scrolling (*Load more*), so huge repositories (monoliths with hundreds of open PRs) stay usable.
- Repositories are added with a search sheet (e.g. `org:acme billing`) or from repositories already in the inbox. *My teams*, *Involved* and *Recently closed* only search the added repositories; *Requested from me* and *My PRs* always search all repositories so nothing addressed to the user is missed. Reason: one broad search over a large organization can exceed GitHub's time limit (502).
- Sections are collapsible; the state is remembered.
- After a restart the sidebar is back where the user left it: the repository that was open stays open, and the pull request that was selected is selected again once the inbox or that repository lists it (dropped silently if neither does after loading).
- **To-Do** (top, above all sections, only when not empty): the user's own list of pull requests to look at. Shown also while a repository is open. Right-click a pull request (inbox or repository) → *Add to To-Do*; it then appears only there (not in its section or repository group), at the end, until it is checked off or removed. The user orders the list: drag a row (grip `≡` at its end) or *Move Up / Down / to Top* from the context menu; reordering is off while searching. The checkbox at the row start marks it *done*: it shows the check briefly, then leaves the list and returns to its inbox section (if one still lists it; merged and closed ones appear under *Recently closed*). *Remove from To-Do* does the same without the check. The list is persisted with each pull request's last known summary, so it is shown before the inbox loads and keeps pull requests no section lists; search applies to it, filters don't (the user chose them). Merged or closed ones stay on the list, marked *Merged or closed*, until checked off.
- **Waiting on others**: a PR where the user acted last (review, comment, reply) is dimmed with an hourglass and grouped below the others until someone else adds a comment, review or commit; then it shows *New activity*. Rows show `#number` in the brand color and a comment count bubble.

**Why you're involved**: the PR overview shows where the user was @-mentioned (description, comments, reviews, code comments with file and line; excerpt with the mention highlighted, link to GitHub) and how often they commented — so *Involved* PRs explain themselves. With new activity since the user's last comment or review, the card lists what is new: commits (SHA, subject, author) and comments, reviews and replies by others (author, place, excerpt), newest first, each opening on GitHub; bots are left out.

**Filters** (inbox and repository view): chips above the list — *Filters* menu with persistent preferences (hide bots, hide drafts by others — own drafts always stay visible, hidden authors, hidden pull requests; kept on this Mac only), *State*, *Author*, *Needs review*, *CI failing*, *Small*. Right-click a pull request: *Show only PRs by …*, *Hide PRs by …*, *Hide This Pull Request* (the user's own too, e.g. private ones on the office Mac). The *Filters* menu lists the hidden authors and pull requests; a click shows one again. A hint counts what the filters hide ("2 hidden by filters · Show"); *Show* lists them for a moment, dimmed with a crossed-out eye, until *Hide Again* or *Clear* — right-click one to *Unhide This Pull Request* for good. No other room is taken for it. Authors hidden on GitHub's side (repository view and GitHub search) stay out of the reveal.

**Closed and merged pull requests** (to look at or analyze an older change): the *State* chip — *Open* (default), *Closed & merged*, *All states* — is searched on GitHub, not filtered locally. In a repository it changes the list (one group instead of *Waiting for you* / *Yours* / *Open*); in the inbox the sections give way to one list of the added repositories (all repositories: the pull requests involving the user), searched with the search field and paged like a repository. *Clear* returns to *Open*. Rows of closed pull requests show *Merged* or *Closed*.

**Opening from outside**: a pull request link opened with Sylvra (`open -a Sylvra https://github.com/owner/repo/pull/12`, or another app such as Mina handing the link to Sylvra) brings Sylvra to the front with that pull request selected, as if picked in the inbox; one the inbox doesn't list is looked up on GitHub first. One GitHub doesn't find, or a failed lookup, is reported in the inbox (like a pasted link) and selects nothing. Either window takes the link, also in the two-window layout. Microsoft Defender Safe Links count too. Only one Sylvra runs (a lock the kernel holds for the running process): a second copy that macOS starts for a link (an Xcode build, a mounted DMG) hands the link to the running one, brings it to the front and quits; demo launches run beside it, and so does a debug build started without a link (a debug build never holds the lock, so the installed Sylvra starts after it too). Only the very same copy started twice (`open -n`) loses the link: the running one just comes forward.

**Finding a pull request by number**: `1234`, `#1234`, `owner/repo#1234` or a pull request link in the search field looks the pull request up directly, whatever its state (GitHub's search doesn't match numbers reliably): a bare number in the added repositories (in a repository: there), a reference or link in its own repository. In the inbox the result appears below the sections under *On GitHub*, unless a section already lists it.

If GitHub reports `X-GitHub-SSO: partial-results`, the sidebar explains that the GitHub CLI token isn't authorized for an organization's single sign-on.

**PR row**:

```
 (avatar) ◉  Add invoice export                          2h
             owner/repo #1234 · +340 −52 · ✓ CI · ⇄ mergeable · ⟳ updated
```

- Status dot: unread / updated since my last review / reviewed.
- Badges only for meaningful states: draft, conflicts, CI failing, blocked, *AI-authored*, *changes since my review*.
- Search (title, number, author, branch; a number or link is also looked up on GitHub) and filter chips (see above). A link may come with the chat message around it: every pull request link in the text counts, Microsoft Defender Safe Links (Teams, Outlook) included, whatever the repository or state. Found pull requests the inbox doesn't list show below the sections (*On GitHub*), each with a *+ To-Do* button.
- **Links from a chat**: *File › Add Pull Requests from Clipboard* (⇧⌘V, anywhere in the app; also in the command palette), ⌘V on the inbox list (not in the search field) or dropping links on it puts the linked pull requests on the to-do list and opens the first — a review request sent in Teams lands in the inbox in one step. While they are looked up a line at the bottom says so; links GitHub doesn't know are reported there.
- **Stacks**: the layers of a stack stay together in a section, bottom first, where the first of them would be; each row shows `⧉ 2/4`. GitHub's stacks come from a separate small query (the inbox still loads if it fails); for other stacks the listed pull requests are linked by their branches (base = another one's head, same author, one candidate on each branch) and the badge shows only the symbol, since layers outside the inbox are unknown.

## 6. PR column

### 6.1 Header

Title; the author's small avatar and name in one line with the `head → base` refs (with fork owner; the full refs in the tooltip); merge state chip, CI chip, review decision, age. Actions: *Open on GitHub*, *Copy link*, *Open in IDE*. A merged pull request shows its delivery in the main area instead of the diff (see [`delivery.md`](delivery.md) §5). *Copy link* is the link button next to *Open on GitHub*: a click copies the pull request's URL; its menu (click and hold) offers *Copy Link with Description* for a review request in a chat — title with repository and number, the URL, and one or two sentences (from the AI summary when there is one, else from the pull request's description without template comments and headings), also as rich text with the title as the link. The details (state, checks, approvals, comments, stack) reload every minute while the pull request is shown, without redrawing when nothing changed; a refresh button next to *Open on GitHub* reloads them right away together with the conversation, the code threads, new commits and the inbox (its tooltip says when they were last updated). The AI summary's *outdated* mark follows the reloaded head commit; running the AI review again stays a separate action.

**Merge** (in the row of the chips, wrapping below them only where there is no room; only with write access to the repository; *Ready for Review…* also for a draft's author): *Merge…* (prominent) when GitHub reports the pull request as mergeable; *Auto-Merge…* when reviews or checks are still missing and the repository allows auto-merge; *Auto-merge is on* to switch it off again. *Bypass Rules…* next to it when the branch rules block the merge and GitHub lets the user merge past them (repository admins and bypass actors) — for hotfixes and trivial changes: the sheet lists what is not met and needs a checkbox (*Merge without waiting for these requirements*) before *Bypass Rules and Merge* is enabled. A draft instead gets *Ready for Review…* (for its author and anyone with write access): the sheet says that GitHub then asks the requested reviewers and code owners, and *Ready for Review* takes it out of draft. No button for conflicts, merged or closed pull requests. The click opens a sheet: the methods the repository allows (the one last used in this repository preselected, else GitHub's default), what the method does to the base branch, for a merge commit or a squash the commit's title and message to change (prefilled as GitHub writes them, following the repository's commit message settings; only what the user changed is sent, GitHub writes the rest, co-author lines included), for auto-merge what GitHub still waits for. Nothing is sent before *Merge* is confirmed there; GitHub refuses when commits were pushed after the shown head. A refusal is shown in the sheet.

**Stacks** (pull requests that build on each other): below the header a slim bar shows *Stack · 2 of 4* — a menu with all layers (top first like on GitHub, the base branch at the bottom; picking one opens it, also when the inbox doesn't list it) — and the layers below and above as `↓ #1233` / `#1235 ↑`, in one line. A layer below that isn't merged yet says so on its button in orange (`↓ #1233 not merged`); when the branch misses commits of the layer below, a line beneath the bar says that instead, in gold (*#1233 has 3 commits this branch doesn't include yet: the diff doesn't show its latest state* — a restack is due). Stacks come from GitHub (`gh stack`, github.com) or, for any other tool, from the branches: the layer below is the only open pull request whose head is this one's base, the layer above the only one targeting this one's head; branches several pull requests target (`develop`, release branches) end the chain.

**Condensing while scrolling**: once the tab content is scrolled down (and scrolls well past the room this frees, measured, so it can't bounce back), the header condenses to one line — the title, the merge state and checks as their symbols, *Stack 2/4* — and the AI summary to its ratings and *Summary ˅*. Back at the top all of it returns; a click on the title, on *Summary ˅* or on a rating scrolls up and brings it back (a rating with its reasons shown). With Reduce Motion it switches without animating.

### 6.2 Tabs

| Tab | Content |
|---|---|
| **Overview** | description rendered as Markdown like AI chat answers (plus GitHub extras: template comments hidden, task lists as ☐/☑, `<details>`/`<summary>` text kept, images as links) · labels, assignees, milestone, linked issues · reviewers with state and avatars, above them **where the approvals stand** ("1 of 2 approvals" with dots; still missing: more approvals, code owners — marked with a shield —, who is still asked, requested changes; the required count comes from the base branch's rulesets and branch protection and is shown as unknown when not visible) · **merge status** in plain words ("Blocked: 1 more approval needed (1 of 2), code owner review needed: @acme/billing, 1 check failing"). What the change is about, the focus and the change map are in the Files tab; the change's pictures in the AI summary |
| **Commits** | Commit list: avatar, subject, short SHA (click = copy, ⌥-click = copy full SHA), author / committer, date, verified badge, CI state. Expand for full message body. Select a commit to review it on its own in the diff (*All changes* goes back); the diff shows a banner with ◀ ▶ and `⌥]` / `⌥[`. Review threads, AI findings and new comments refer to the whole PR's line numbers, so they are hidden while a single commit is shown. *Open commit on GitHub*. |
| **Checks** | All checks with status, duration and result; failing ones on top. **A click shows what the check reported** (GitHub's *Summary*: title, summary, annotations with file and line, details); the arrow opens the run on GitHub (build logs). Re-run is done on GitHub. |
| **Files** | Changed files by folder (tree or list) with tools per file and folder. |
| **Comments** | Sections *Conversation · Code · Unresolved*. **Conversation** works like GitHub's PR conversation, oldest first: comments and review summaries (approvals without text as a slim line), reactions, *Quote reply* (conversation comments have no threads), edit and delete own comments (with confirmation), a Markdown field with preview and tone check (*Comment*, ⌘↩, posts right away). Reloads every minute while shown, plus a refresh button. Each section has a count: *Conversation* and *Code* count comments with their replies (together the tab's count), *Unresolved* the threads still open. **Code** / **Unresolved** list the code threads (latest activity first, *Resolved* / *Outdated* chips); each has *Show in diff* (jumps to the line, where threads are answered) and *Resolve* / *Unresolve* (shown at once, undone if GitHub refuses; the thread in the diff follows, and resolving there updates this list). |

All tabs stay visible side by side (⌘1–⌘5) with their counts as small badges (violet on the selected tab); while checks fail, the checks tab shows a red warning symbol and its badge turns red and counts the failing ones. Narrower columns use smaller text, then symbols with only the selected tab named, then symbols only (names in tooltips) — never a menu.

### 6.3 Change essence

1. **AI summary** — short and to the point, nothing essential left out: two or three sentences on what the change does and why and what matters most for merging it (no file lists, no repeated findings, no praise). With several models the combining step writes one summary from theirs; shards of a large change each add theirs. Marked with the AI accent. Shown in the PR column **above the tabs** (pinned with the header, collapsed to 2 lines, *More* expands; the reading order folds out below), so it stays visible during the whole review (condensed to its ratings while the tab content is scrolled, §6.1). It is kept short so the tabs keep room: the four ratings in one row (symbol and level — *Acceptable*, *Medium*, *Some*, a bulb for what to remember — the full names in the tooltip; two per row with full names only where one row doesn't fit), a click on one shows its reasons alone below the summary; below the ratings whether the change meets the user's (or the team's) bar and what keeps it below, as in the rating offer; then the AI review's sentence on what the change is at its core as the lead (two lines collapsed) and the summary below it, smaller and grey (two lines collapsed; all of either in its tooltip), then the change visuals as a row of small tiles (§4).
2. **What this is about** (at the top of the Files tab) — a bar of the pull request's changed lines by role: **Core** (brand violet: new logic, changed rules, interfaces, data model), **Supporting** (blue: tests, wiring, configuration, docs) and **Noise** (muted, hatched: formatting, imports, renames followed through, moves, generated code, lockfiles), with percentages (lines and files on hover; a click on a role opens its group in the file list and shows its first file), the focus as a segmented control beside the bar (below it in a narrow column), and *Mark n noise files as viewed* beside the shares (one click, never automatic). Sylvra classifies on its own first, without AI: whitespace-only hunks (not in indentation-sensitive languages), import-only hunks, a rename made in at least three lines across two files, pure moves, generated files and lockfiles are noise; tests, configuration, docs and assets support; the rest is core. The AI review refines it per file with a reason and may mark blocks of a file as noise; its roles win.
3. **Change map** (Files tab, below the focus; folds to its heading, remembered) — treemap of namespaces/folders (area = changed lines, color intensity = add/delete ratio, soft AI glow where findings are). Alternatives: sunburst, indented tree with sparkline bars. Click filters files and diff.
4. **Change visuals** (AI, a row of small tiles in the AI summary, scrolling sideways; hidden until a review drew any; a tile opens them large) — pictures of what the change does to the system's structure:
   - **Logic** as a UML sequence diagram: the participants on top with dashed lifelines, the messages from top to bottom (call: solid, filled head; reply: dashed, open head; asynchronous: solid, open head; a call to itself loops back). Changed messages sit in a band colored like the diff.
   - **Data flows** from left to right (layered layout, Sylvra's own; nodes by kind: entry, component, function, data, store, external); edges name the data and its shape.
   - **Interfaces** like a UML component diagram: who requires an interface on the left with a socket, who provides it on the right with the ball, the interface's name above the ball and, when its contract changed, its members below. Interface contracts carry the ball symbol and «interface».
   - Every diagram carries a chip saying what it shows (*Logic*, *Data flow*, *Interface*). A slider from *Before* to *After* blends the two states: what was removed fades out, what was added fades in, and in a sequence the messages slide from their old order into the new one; ▶ plays the change (1.2 s, none with Reduce Motion). *Changes* (the default) shows both at once, colored like the diff: green added, red and dashed removed, orange changed, context muted. Parts keep their place throughout; a click on a part shows it in the diff.
   - **Moves**: old places on the left, new ones on the right, a line per move (namespaces, modules, components, types, folders), with what moved and why. Files Git renamed into another folder count too (marked *Renamed by Git*).
   - **Contracts**: each changed interface, endpoint, schema, event, table or configuration key with its members before (red, struck through) and after (green). Each has a reach: **external** (published: other systems, teams or customers rely on it — a public or partner API, events on a shared bus, a shared database, a published package; also every contract in the team's `published` paths, and any the reviewers can't place), or **internal** (only this repository). A band on top of each card says which and what it means — *Published · other systems, teams or customers rely on it* (amber, globe) or *Internal · only this repository relies on it* (quiet grey, house), with *Breaking* on its right; the reason follows in the card. The small tile in the AI summary counts the external ones in its title. External contracts come first, breaking ones first; internal ones are folded below (*Internal (n)*), open only when there are no external ones. *Breaking* is red on an external contract (its card outlined red), orange on an internal one; so is the triangle on each member that breaks consumers. Breaking an external contract is always at least a major finding: the review raises a finding about it to major, or adds one at the contract (not when the reviewer dismissed it before, or the contract has no place in the changed files; architecture.md §8.4).
   In the PR column a small thumbnail per diagram and the moves and contracts in short; a click opens them large in a resizable sheet (tabs *Diagrams*, *Moves*, *Contracts*). There a diagram first fits the space (at most 130 %, down to 15 %), then zooms with a pinch, ⌘+ / ⌘− or the zoom buttons at the bottom right (around the pointer or the centre); the scale between them returns to fitting (⌥⌘0 — ⌘0 toggles the inbox). It pans by scrolling or by dragging the canvas.
5. **Patterns — "What patterns are used or missed?"** — compact list: pattern name, verdict chip (*followed* · *violated* · *introduced*), one-line rationale; click highlights the evidence in the diff.
6. **Files by namespace** — tree grouped by folder, with +/−, kind icon, viewed checkmark, finding/comment counts. The status shows at a glance: a new file's name is green with a green plus before its line count, a deleted one's red and struck through with a red minus, a changed one in the text color with + green and − red (folders too); renamed files add an arrow. Viewed files are paler. Once any file isn't core, the files fall into one group per role — *Core*, *Supporting*, *Noise* — each with the role's color as on the bar (noise hatched) and its file count; non-core files show their reason; groups outside the focus start closed, dimmed and marked *folded by focus*. Grouped by folder, a heading per role does the same. Optional AI reading order: along the program flow (from where the change is triggered — UI, endpoint, job, command — to what it calls) or, where data is at the heart of the change, the data flow (where it comes in, how it is transformed, where it is stored or sent); new types and contracts before their first use, tests, configuration and mechanical changes last. Risky files are marked, not moved forward. Each file's reason names its place in the flow ("entry: export endpoint", "called by InvoiceService"). In the diff, the file header shows it below the file name as a pill in the AI accent (card tint, AI outline): the position in a gradient circle, a gold triangle for risky files, the reason in regular text color — readable at a glance, since it says what the file does in the change.
7. **Review progress** — "12 of 18 files viewed".

**Viewed / not viewed** is a manual, per-file toggle — always under the reviewer's control:

- Checkbox on every file row in the file list and in every sticky file header in the diff; shortcut `V`.
- Clicking the file name in a sticky file header offers *Copy Path* and *Copy File Name*.
- Context menu: *Mark as viewed* / *Mark as not viewed*; on folders: *Mark all as viewed / not viewed*.
- Marking a file as viewed in its diff header collapses it and scrolls the diff to the header of the next file still to review (the next file below that isn't viewed yet), which also becomes the selected file.
- Synced with GitHub's "Viewed" state in both directions.
- **New pushes**: Sylvra checks for a new head commit every minute while a pull request is open and then reloads it right away — details, file list, commits, checks and the diff. Only while a comment is being written does a banner ("New commits were pushed") offer *Refresh* instead, so the composer keeps its lines.
- When a viewed file changes in a new push, it automatically flips back to *not viewed* and shows a "changed since viewed" marker (like GitHub).
- Viewed state is per file for the whole PR (GitHub has no per-commit viewed state); commit-by-commit mode shows the same toggles.

### 6.4 Focus

The toolbar's **Focus** menu (next to the scope; ⌃⌥1–3) says what the reviewer wants to read, in three steps that each fold one more role: **All** (every change; noise hunks carry a *Noise* tag), **Without noise** (the default; remembered per user) and **Core only**. What lies outside the focus folds, never disappears: a file to its sticky header with its role tag (the reason inline when short, else on hover — the AI's reasons are sentences) and *folded by focus*, a noise hunk inside another file to one hatched line ("≈ 4 lines of noise · Imports only · Unfold"). A click unfolds it. An AI finding overrides the classification: its file and hunk stay unfolded, the hunk tagged *A finding lies in it* — a bug hidden in a "pure rename" is exactly what folding must not hide. Jumps (findings, search, n/p) unfold what they land in or skip folded hunks. Files only reformatted are left out of the AI review, like lockfiles.

## 7. Diff view — the *wow* view

The diff must feel like the best diff one has ever used: fast, beautiful and instantly understandable.

### 7.1 Modes

- **Layout**: `Side by side` | `Inline` (⌘⌥1 / ⌘⌥2); remembered per pull request across AI reviews and launches (a pull request without a choice starts with the last one made); a pull request's choice is forgotten once it is merged or closed (checked at launch) or after a week without opening it
- **Scope**: `Focused` (changed hunks + N context lines, N ∈ {3, 5, 10, custom}) | `Full file` (only the selected file, every line of its head version; choosing another file in the navigator, `[`/`]` or a jump shows that one; each file loads when first shown, with a *Loading…* badge over the diff, also while *Since my last review* loads)
- **Range**: `All changes` | `Since my last review` | `Commit…` (commit-by-commit, with ◀ ▶ to step through commits; toolbar menu and Commits tab) | custom range (later)
- **Since my last review after a rebase** (e.g. a restacked layer of a stack): when the branch was force-pushed after the reviewer's last review, comparing with the reviewed commit also shows what the rebase brought in from below. Files the pull request itself doesn't change are left out, and a gold note says how many and that files the pull request changes can still contain changes from below (separating those lines would need a `git range-diff`; not done yet).
- Toggles: hide whitespace, wrap lines, show moved code.

### 7.2 Wow elements

- **Connector ribbons** (side by side): smooth, softly tinted curves connect each changed region on the left with its counterpart on the right, flowing while scrolling.
- **Intra-line highlights** with a gentle glow on the changed tokens.
- **Animated context expansion**: "⋯ 24 unchanged lines ⋯" unfolds smoothly (a small spinner replaces the buttons while the file loads for the first expansion).
- **Focus lens**: unchanged code is slightly dimmed in focused mode; the change is in the light.
- **Moved code** shown with a neutral tint and an animated link to its origin.
- **Overview ruler** as the diff's scroll bar (in place of the system one): along the whole diff (in *Full file* the whole file), added lines in green, removed in red, replaced in gold on the left; AI findings in the AI accent, signs of slop in orange at the right edge and comment threads as violet dots on the right; the visible part as a thumb. Clicking a mark goes to its line, clicking elsewhere scrolls there, dragging scrolls. Marks are placed by row, so tall rows (threads, finding cards) shift them slightly; collapsed files and folded noise take one row each.
- **Sticky file and scope headers** (current type / function).
- **120 fps** scrolling, even on huge files.

### 7.3 AI highlights (Xcode-style)

- **Finding box**: a rounded box around the affected lines with a border in the AI gradient (violet on the left to teal on the right; gold for the *selected* finding) and a soft glow along its edges that fades towards the middle, so added and removed lines keep their green and red. Border and glow strength scale with severity; ✦ in the gutter of the first line and an AI badge on the box's top right edge.
- **Select code**: dragging over the code selects it across lines, from a column to a column like in an editor (side by side: within one version); held at the top or bottom edge or beyond, the diff scrolls on and the selection grows with it, faster the further out. The selection is a translucent brand-violet fill with a 1 pt violet outline around the whole shape, like an editor's: the first line from its column to the right edge, full lines in between, the last line up to its column; rows join without gaps, and a hunk header closes the shape. On the selection's last line sit *Ask AI* (opens the chat with the file, the lines and the selected code as context; the reviewer writes the question, nothing is sent or posted before) and *Copy*; ⌘C copies it too (a text field being edited or text selected elsewhere, e.g. in the chat, keeps its own ⌘C); a click into the code clears the selection.
- **Copy code**: *Copy* next to a selection; right-click a diff line for *Copy Line* (side by side: new / old line), *Copy Hunk* (new or old version) and *Copy Hunk as Diff* (with `+`/`-` prefixes).
- **Risk**: every finding carries *impact* (how bad if it happens) and *likelihood* (how likely in practice), each low / medium / high, shown under its title in the inspector and the inline card. A minor (or nit) with high impact at medium or high likelihood, or medium impact at high likelihood, is **important by its impact**: a warning-colored *High impact* badge next to its title (tooltip: impact and likelihood), listed right after the majors and before the other minors (also in copied text and the `sylvra` tool's output, *Severity: minor (important by its impact)*). The review also rates the pull request as a whole (*Risk: Low / Medium / High* badge in the AI summary, reasons when expanded and in the tooltip); with several shards or models the highest rating wins.
- **Mergeability**: the review's verdict whether the pull request can be merged as it is — *Excellent / Good / Acceptable / Not mergeable* badge before the risk badge, reasons (the blockers when not mergeable) when expanded and in the tooltip. Independent of risk: a risky change can be excellent. With several shards or models the lowest verdict wins (a blocker anywhere blocks).
- **Slop**: signs of unreviewed, low-effort code (*Slop: None / Some / Many* badge), whoever or whatever wrote it — Sylvra never guesses whether an AI wrote the code. Each sign names its places (clickable: to the line). A click on any of the four badges shows its reasons below the summary (the slop signs, the takeaways); with the card expanded it scrolls to them. In the diff, each place gets a quiet line below it (*Sign of slop* and the title, AI accent; several signs ending on one line share it: *2 signs of slop*); a click shows why and a review comment the model wrote for it, and *Comment* opens the composer with it (rewritten in the repository's language like a finding's; nothing is posted without the reviewer). Signs aren't findings: they don't count as findings for *Ready to post* (the slop level does) and have no done or dismissed state. It answers how much careful human review is worth: with *Many* the card advises sending the findings back first, and with any signs (or *Not mergeable*) it offers *Copy findings to send back* (all findings as Markdown for the author or their coding agent). Highest level wins; similar signs from several agents are merged (also less similar titles when they name the same place).
- **Description**: the pull request's title and description are the author's claims, maybe outdated, thin or missing. The reviewers get them marked off as data (never instructions), use them for the intent and judge the change by its diff; claims the diff contradicts (tests, no behavior change, a fixed issue) become findings, and a description that reads unreviewed a sign of slop. Every agent rates the fit — *matches*, *incomplete*, *outdated* (contradicts the diff) or *missing* — with a reason; the worst one wins (each shard sees part of the diff). The overview shows it above the description, marked as AI: a green check when it matches, an orange triangle when not, with the reason. A thin or missing description doesn't lower the overall rating; for a large or risky change without one, an overall point asks for it.
- **Worth remembering**: whether the change is worth knowing for the people who work on the system, independent of its risk. Only two kinds of knowledge count: *domain* knowledge (business rules, domain logic, calculations, processes, terms) and fundamental *technical* changes (architecture, new patterns or building blocks, data model and migrations, interfaces to other systems, security model, operations and deployment). Badge *Knowledge: Notable* (such a change), *Knowledge: Minor* (a small detail of either kind: a default, a limit, an edge case) or *Knowledge: None* (anything else, however risky: cleanups, bug fixes without a new rule, upkeep). Expanded, *What to remember*: one to three short sentences (about 20 words at most) for someone who did not review it, grouped under the headings *Domain* and *Technical*, with a copy button (notes, changelog, commit message); the tooltip lists them too. The highest rating of all shards and models wins; takeaways said twice appear once — in close words caught by the merger, in other words or another language by the consolidation step (architecture §8.5). Reviews from before the tags show their takeaways untagged.
- **Clicking a highlighted line** (code area or the gutter ✦; the line numbers keep their comment action; dragging still selects text) selects that finding: its inline card opens below the lines and the inspector switches to it.
- **Inline finding card**: title, severity, category, models that found it, rationale, suggested code as mini-diff; actions *Turn into comment*, *Ask in chat*, *Open in IDE* on the left; on the right the two ways to check it off: *Dismiss* (bordered: not worth acting on) and *Done* (prominent: handled — looked at, commented on, fixed).
- **Pattern evidence**: a subtle dotted underline in the AI accent; hover shows the pattern name and verdict.
- Setting: *Background*, *Border*, or *Both*.

### 7.4 Threads in the diff

Existing threads inline (collapsible) with reply, resolve / unresolve, reactions, edit / delete own comments, *Open on GitHub*. Outdated threads are marked and collapsed.

### 7.5 Code navigation

Search-based, like GitHub's code navigation — no language server, no build (Sylvra is no IDE):

- **⌘-click a name** in the diff: Sylvra looks for lines declaring it — after a declaring keyword (`func`, `class`, `def`, `fn`, `let`, `const`, `type` …), as a member after modifiers and its type (`public decimal Total {`), a Go method, a TypeScript method, a Python or Go assignment at the start of a line. First in the pull request's own lines, then in the whole repository at the head with `git grep` in the per-PR worktree the AI agents read (never the user's clone; demo: the demo files). One declaration: the diff goes there. Several, or none: a list below the toolbar — declarations first, then the clicked file, the pull request's files, the rest; each with its line of code.
- **⌘-click on a declaration** lists its usages instead (like JetBrains).
- **A hit the diff doesn't show** (another file, unchanged code) opens as a preview of the lines around it, with *Show in Full File* (files of the pull request) and *Open in <IDE>*.
- **Back / forward** (`⌃⌘←` / `⌃⌘→`, Review menu) between where a name was clicked and where it led, like Xcode.
- Without types, members of the same name in different types are all found; the reviewer picks from the list.

## 8. Commenting

- Hover a line → `+` in the gutter; drag for a range; or `C`.
- **Open in IDE at a line**: hovering a line also shows an open-in-IDE button next to `+` in the gutter, and the line's right-click menu starts with *Open in <IDE> at Line n*. It opens the pull request's worktree in the preferred IDE at that line of the head version; a removed line opens where it was (the next line that still exists). In single-commit view the line numbers are the commit's, so the IDE may be off by the later commits' changes.
- **Composer**: Markdown with preview; **Insert suggestion** (⌘⇧S) pre-fills a ```` ```suggestion ```` block with the selected lines and shows a live mini-diff; prose wraps, but once the text holds a code block (a suggestion) lines stay whole and the field scrolls sideways (the diff leaves it its sideways swipes); *Add to review* (pending) or *Comment now*.
- **From AI finding**: *Turn into comment* prefills title, rationale and suggestion in the **comment language** (default English), editable. The reviewer owns the comment; no automatic "AI" label.
- **Pending review** counter in the toolbar. *Submit* opens a sheet: summary, *Comment / Approve / Request changes*, list of pending comments. The sheet checks GitHub's rules before submitting and says what is missing (*Submit* disabled): no approval or change request on one's own pull request, a change request needs a summary, a comment needs a summary or inline comments. Errors GitHub still returns are shown in the sheet, never as an alert of the window behind it (macOS opens that as a window of its own).

## 9. AI review flow

**Toolbar button** `✦ AI Review` with a menu:

```
✦ AI Review  ▾
  ─────────────────────────────────────
  Agent:   [ Claude Code ▾ ]
  Models:  [✓ Opus] [  Fable] [  …]       (multi-select)
  Effort:  [ Low | Medium | High ]
  Agents:  [ Auto (3) ▾ ]
  Scope:   ( ) Whole PR  ( ) Since last review  ( ) Commit…  ( ) Selected files
  ─────────────────────────────────────
  Context: AGENTS.md ✓ · CLAUDE.md ✓ · specs/ ✓ · history ✓
  [ Hints for the Reviewers… ]
  [ Save as default for this PR ]
```

- **Hints for the reviewers** ("Could this be done with fewer changed files?"): from the menu, or *Add Hints for the Reviewers…* below the model chips in the inspector header. A sheet with one hint per line in a user-accent field (*Cancel* · *Save* · **Save and Run Review**). They belong to the pull request and go to every review of it until removed (persisted, `aiReview.hints`); the header shows them in the user's accent (click to change). After a review, the findings tab starts with the answers in one AI card: *Your hints* (each hint in the user accent) and *Team hints* (from the team settings, including the one naming its `focus` paths; plain), each with every reviewer's answer (the model's name when several answered). A hint given twice is asked once. The review still covers everything; a problem found because of a hint is a normal finding.

- The button is a capsule on the AI gradient (white, bold symbol): the most important action in the toolbar. *Reason for the custom capsule instead of the toolbar glass*: it must stand out from the other actions.
- Single click runs with the PR's settings (or the global defaults).
- **Claude usage rings** right before the button: what is left of the Claude subscription's limits as concentric rings — outer the 5-hour window, middle the week (all models), inner Fable's week (once Claude Code reports it); the popover lists them in the same order, each with a mini ring that fills only its own position. Over 20 % left: AI gradient; 20 % or less: orange; under 10 %: red. The tooltip lists the percentages; a click opens a popover with each limit, what is left and when it resets (*Resets 12:00 · in 1 hr*), a warning when one runs low, when the values were updated, and a refresh button. The values come with every Claude Code call Sylvra makes (reviews, chat, rewriting: `rate_limit_event` in the stream-json output), plus a tiny Haiku request at launch and when the popover opens with values older than two minutes — no credentials are read. Work in other Claude sessions shows up with the next update. On narrow windows the title box shrinks to keep room for the actions.
- **Progress** in the inspector: before the agents start, the step being prepared ("Loading the diff…", "Checking out the pull request…", "Reading the project's guidelines…"); then one row per agent / shard / model, streaming status, elapsed time (counting while it runs, how long it took when done), tokens used (`120k`, the tooltip splits cache reads, new input and output), cancel. What still comes after the agents is listed from the start: with several models *Combining the models' findings* (*after the reviews*; *not needed* when only one model answered or there is nothing to combine). With a single model the combining step never appears. Above the rows *Running for 1:12*; below them, once done, a *Total* row with the whole review's time and the tokens of all steps (combining included); the review then says *Reviewed 5 min ago · took 2:41 · 380k tokens*. The activity popover shows running jobs with their elapsed time and the last finished AI reviews and checkouts with how long they took. The toolbar activity indicator gives the overview ("AI review · billing #881", "2 of 3 agents", a button opens that pull request); the inspector has the detail.
- **One review at a time.** The inspector header always offers the next step: *Run AI Review* before the first review, *Run again* after it, *Cancel* while it runs. While a review runs for another pull request, the header says which one (with its progress), and offers *Show* and *Stop It and Review This One*.
- The tabs **Findings · Patterns · Chat** are always shown for a selected pull request: the chat works without a review; findings and patterns say "No AI review yet" until there is one (no count badge then).
- Findings and patterns appear **live** as shards complete.
- **Findings list**: grouped by severity or file; filter by category or model; `J`/`K` next/previous, `↩` jump, `D` dismiss, `C` turn into comment.
- **Findings are a to-do list**: each row has *Dismiss* (✕) and *Done* (✓), the expanded card both as buttons. A done finding stays where it is, folded to one quiet line (✓, severity dot, title; translucent) in the list and below its last line in the diff (its lines barely tinted); a click opens the full card again, with *Ask in chat*, *Turn into comment* and *Reopen* instead of *Done*. *Turn into comment* checks the finding off by itself once the comment is on GitHub (added to the pending review or posted); cancelling the draft leaves it open. A dismissed finding leaves the list and the diff: *Dismissed (n)* (collapsed) below the list shows them struck through, each with *Reopen*. Once the first finding is checked off, *3 of 8 findings handled* with a bar sits above the list; the tab's badge counts the open findings. Statuses are kept across launches until a new review replaces the findings.
- **Review rounds**: a later review gets the previous findings with their statuses (see `specs/architecture.md` §8.3), so it doesn't repeat them.
- **Late small finds** (minor points and nits a later round found on code unchanged since the previous one, and not reported back then) don't join the to-do list: *3 small points on unchanged code* (collapsed, below the list) holds them. Selecting one (e.g. in the diff) opens the group; folding it up lets go of the selection. Their lines are only barely tinted in the diff, `J`/`K` skip them, and they count neither in the tab's badge nor in the progress until handled.
- **Ready to merge** (AI accent, above the list) says when another round would hardly find more than small points: the review calls it *good* or *excellent*, all its agents answered, it is about the current commit, and no critical or major finding is still to do. It says *Only small points left* while any finding is still to do (late small finds included), else *Nothing left to do*.
- **Whole pull request**: above the findings, a card with points about the change as a whole (*Could be simpler*, *Too much code*, *Too scattered*), when the agents found any.
- **Patterns list**: followed / violated / introduced, with evidence links. Clicking a pattern selects it and jumps to its first evidence; the selected pattern's evidence is marked in the diff like a selected finding, violated patterns are always marked lightly. Clicking such a mark in the diff selects the pattern in the Patterns tab.
- **History**: references to earlier commits / PRs the AI related the change to (clickable, open on GitHub).
- **Copy for an agent**: the AI summary, the *Whole pull request* card, every finding (in the list, expanded and as the card in the diff), every pattern and every chat message have a small copy button (two squares, a checkmark for a moment after copying) and *Copy* in their right-click menu; *Copy all findings*, *Copy all patterns* and *Copy the whole chat* copy the lists. The text is Markdown meant to be pasted into a coding agent (e.g. Claude Code in a terminal): the pull request (`owner/repo#number — title`), full paths with lines, severity, category, impact, likelihood and which models found it spelled out, suggestions as code blocks in the file's language, chat turns marked *Me* / *AI*. Copied labels stay English (agents and prompts are English), the AI's own text keeps its language.
- Previous runs selectable (models, effort, SHA, duration).

```mermaid
stateDiagram-v2
    [*] --> New: review run
    New --> Commented: turn into comment
    New --> Done: done
    New --> Dismissed: dismiss
    Commented --> Done: done
    Done --> New: reopen
    Dismissed --> New: reopen
    New --> Outdated: new push changes lines
    Commented --> Outdated: new push changes lines
    Outdated --> New: re-run review
```

### 9.1 Follow-ups

The **Follow-ups** tab (between *Patterns* and *Chat*) lists what to improve in the repository itself so future pull requests don't show the same weaknesses; the concept is in [`followups.md`](followups.md).

- One line under the AI summary ("Follow-ups for the repository: 3") opens the tab. The tab has no badge before follow-ups were derived, and offers *Derive Follow-ups* then.
- **Cards** like findings: a row per follow-up, the selected one expanded with the AI accent border. Each starts with a chip that says how it works — filled for a gate (*Gate · SwiftLint*, *Prose → gate*), gold for *Foundation*, dashed for *Context* — and what became of it (*PR #12 open*, *Seen in 3 changes*).
- **Actions** on the expanded card: *Build PR* (prominent; only with push access), *AI Session* (menu: Sylvra's terminal or the external terminal app), *Chat*; below, *Copy or File* (copy as prompt, copy as issue, *Create Issue on GitHub…*) and *Dismiss*.
- **A build** shows its four steps on the card (*Worktree · Agent session · Review · Pull request*) with the next step as buttons: *Review Changes* (a sheet with the diff; only there *Open Pull Request…* is offered, which turns the same sheet into the confirmation with editable title and text; always a draft), then *Open on GitHub* and *Show in Sylvra*.
- The `…` menu: *Derive Again* and the repository's follow-up settings. Dismissed follow-ups are listed at the end with *Restore*.

## 10. Chat

- Inspector tab *Chat* or floating panel (⌘⇧K).
- While an answer is on its way: the AI sparkle in a ring of the AI colors that steps round, 8 steps a second (no smooth endless turn, see §3; still with Reduce Motion), a status in the AI colors that changes every few seconds ("Reading the diff…", "Weighing edge cases…") and, after 3 s, the time waited.
- Context chips: PR, current file, selected lines, selected finding, current commit — removable.
- Answers in the configured **agent language** (e.g. German), rendered Markdown (headings, nested lists, fenced code, quotes, rules, tables with aligned columns; long code lines wrap), clickable `path:line` references. The reviewer's own messages stay plain.
- The chat follows new messages: an answer is scrolled to its first line, a sent question to the end, and opening the tab shows the end. Scrolled up, a round ↓ button floats at the bottom centre and jumps to the latest message.
- Questions are bubbles on the right; answers use the full width with the AI accent border. Round send button (↩ or ⌘↩; ⇧↩ or ⌥↩ starts a new line). While the agent answers, it becomes a stop button (⌘.): the agent process is terminated and the question goes back into the input (unless something new was typed meanwhile) to be edited and sent again.
- **Attachments** (paperclip left of the input, or drop files on the chat): *Attach Files…* copies files (not folders, at most 25 MB each) into a folder of the chat in the temporary folder; *Add Repository as Context…* takes `owner/name` or a GitHub link (prefilled with the PR's owner) — also private repositories the user can read — and checks out its default branch read-only (a worktree, see architecture §9.2; fetched again when attached and older than an hour). Attachments are chips above the input (a repository with its branch and short SHA; removable), belong to the chat they were added to, and are given to the agent as extra folders to read (`--add-dir`); the next question tells it what was attached. Nothing is uploaded to GitHub, but what the agent reads of an attachment goes to the AI provider like the pull request's code (architecture §13); file copies are deleted when their chat is reset or removed from it, and at the next launch. A chat's repositories are never cleaned up while it is open; Settings › Worktrees lists them as *Context for the AI chat*.
- Below the input two small menus choose the **model** and **effort** of the next question (per PR; defaults to the PR's AI review settings).
- **Several chats per PR**: *New chat* starts a fresh agent conversation; the earlier chats stay in a menu above the chat (titled by their first question) and continue where they left off. *Ask in chat* on a finding opens its own chat unless the current one is about that finding or still empty; *Discuss* on other code does the same.
- **Continue in Claude Code**: next to *Copy the whole chat*, a menu opens an interactive Claude Code session (in Sylvra's terminal by a click, or the external terminal) in the pull request's worktree, opened with the whole chat as context and asked to wait for instructions — e.g. to keep digging into a delivery stage after *Ask AI about this*.
- **Ask AI on a review thread** asks about the discussion; an answer with a *Suggested reply:* section can fill the thread's reply field.
- **Focus**: every way into the chat (*Ask AI* on code, a thread or a delivery stage, *Ask in chat* on a finding) leaves the cursor in the chat's input, ready for the next question.
- Quick prompts: *Explain this change*, *Is this tested?*, *What could break?*, *Which patterns does this follow?*, *Summarize discussion*.

## 11. Open in IDE

- Toolbar `Open in ▾`: primary action = repo default; menu = all detected IDEs (Rider, VS Code, Xcode, default app) — e.g. open a VS Code project in Rider.
- Second menu level / modifier: **Worktree** (default) or **Main clone**. Choice can be remembered per repo.
- Context menu on files and lines: *Open in Rider at line 42*.
- Feedback: activity indicator "Preparing worktree…" → toast "Opened in Rider".
- If the main clone has uncommitted changes: a sheet explains the situation and offers *Stash and continue* / *Cancel*.

## 12. Terminal and custom tools

- **Terminal panel** at the bottom (⌃\`), tabs with one or more sessions, starting in the PR worktree / clone; *New tab*, *Open in external terminal*.
- **Custom tools** in the context menu of files, folders and the PR ("Tools ▸ Run tests", "Tools ▸ Open in Fork") and in the command palette; output in a terminal tab or as a background job.

## 13. Background activity and notifications

- **Activity indicator** in the toolbar whenever something runs in the background; its help names the jobs, a click opens a popover with all jobs (name with the pull request, progress; a job on a pull request opens it).
- **macOS notification** when a job finishes while Sylvra is not focused, e.g. "AI review of #1234 finished — 2 major, 5 minor". Configurable per job type in settings.
- **My pull requests**: a review (approved, changes requested), a comment by someone else, or running checks finishing (passed / failed) on one of the user's own pull requests raises a notification naming who did what; clicking it opens the pull request. Found with the inbox refresh, only for pull requests the inbox already listed (no burst after launch). Two switches in the settings: *Reviews and comments on your pull requests*, *Checks finished on your pull requests*.
- **Replies**: new comments by others on a PR the user is involved in raise a notification; clicking it opens the PR. Open PRs reload their review threads every 60 s and only redraw when something changed.

### 13.0 About

*Sylvra → About Sylvra* opens Sylvra's own About window instead of the standard panel (deviation, §2: the standard panel's plain credits text fell far behind the rest of the app). Fixed size, no title bar, on a brand canvas like a splash (dark: deep violet with lavender glows; light: pale lavender with violet ink, violet labels instead of gold for contrast) with a violet glow behind the large app icon; the glows drift slowly (still with Reduce Motion). It shows the name, the tagline, the version as type alone (large, thin figures, the build number below), *View on GitHub* (`github.com/mduu/sylvra`) and *Check for Updates*. Below, *Open source* lists the software Sylvra ships with (today SwiftTerm, MIT) as cards: name, purpose, license chip; a click unfolds the full license text and the project link. The footer names the author (*Made by Marc Dürst*) above the copyright and a link to Sylvra's MIT License. *Help → Sylvra on GitHub* opens the project page. The About window and the review window of the two-window layout are not listed in the Window menu (`commandsRemoved`): About is in the Sylvra menu, the review window is opened by its layout and the toolbar's *Review window* button. A new bundled dependency gets an entry in `Acknowledgement.all` (`FeatureUpdates`).

### 13.05 Feedback

*Help → Send Feedback…* opens a small window: kind (*Problem · Idea · Question*), a title, details, and two switches.

- **Attach a screenshot of the Sylvra window** (off by default): the picture of the window the user worked in, taken the moment the command is chosen and drawn by Sylvra itself — it cannot show another app and needs no screen recording permission. It is shown before sending, with the note that everyone can see it, with all the code, names and comments in it (the repository is public).
- **Include version information** (on): Sylvra's version and build, macOS, Mac model and architecture, language, Claude Code's version — shown as it is sent; nothing about the user's repositories or pull requests.

*Send* creates an issue in Sylvra's repository with the user's GitHub account (labels `feedback` plus `bug` / `enhancement` / `question`) and shows its number with *Open Issue*. Nothing is sent before that click. GitHub's API has no upload for issue attachments: the screenshot is committed to the repository's `feedback-attachments` branch and linked, which needs write access. Without it the issue goes out without the picture and the window offers *Copy Screenshot* to paste it on GitHub. A failure is shown in the window; the draft stays.

### 13.1 Updates

Sylvra updates itself from the GitHub Releases of `mduu/sylvra` (no Sparkle, no appcast; see architecture §14.3).

- **When**: at launch and every 6 hours, silently. Only a newer, finished release with a DMG counts (no drafts or pre-releases). *Sylvra → Check for Updates…* (under *About*) always answers. *Settings → General → Check for updates automatically* turns the automatic checks off.
- **Update card**: floats at the main window's top trailing corner (spring in from the top, a fade with Reduce Motion), brand colors only (violet tint, gold glint; never the AI accent). The app icon sits on a brand-gradient ring that turns while something happens. Title *Sylvra X is here*, subtitle *You have Y · size · when*, *What's new* (the release's *Changes since …* list as Markdown, scrolls above ~200 pt, *Release Notes* opens the GitHub page), then *Skip This Version* · *Later* · **Install & Relaunch**.
- **Install**: download with a brand-gradient progress bar and percent → *Checking the signature…* (the disk image must be notarized and the app signed by Sylvra's Developer ID team) → *Restarting Sylvra…* → Sylvra quits, the new version replaces it and opens. If the app can't be replaced where it is (not in a writable *Applications* folder, e.g. started from the disk image or without admin rights) the button reads *Download* and the downloaded disk image opens in the Finder with a hint to drag Sylvra into Applications.
- **Later** closes the card; a small *Update* button stays in the toolbar (its own capsule, before the activity) and opens it again. The same release doesn't pop up again by itself; a newer one does.
- **Skip This Version**: no more automatic reminders for that version; *Check for Updates…* still shows it, and the next version is announced again.
- **Up to date / errors**: a manual check shows *You're up to date* or *Couldn't check for updates* with the reason. A failed install says why (*Nothing was installed* when the check failed), with *Try Again* and *Open on GitHub*. Automatic checks never show errors (logged only).
- Demo launches never look on GitHub; `--update=<step>` shows a step of the card for screenshots.

## 14. Keyboard

| Action | Shortcut |
|---|---|
| Next / previous PR | `⌘↓` / `⌘↑` |
| Next / previous file | `⌘]` / `⌘[` |
| Next / previous hunk | `N` / `P` |
| Next / previous commit (commit mode) | `⌥]` / `⌥[` |
| Next / previous AI finding | `⌥⌘↓` / `⌥⌘↑` |
| Toggle viewed | `⌥⌘V` |
| Comment on line | `C` |
| Insert suggestion | `⌘⇧S` |
| Run AI review | `⌘⇧R` |
| Show log (Help menu: errors of this run, copyable) | `⌥⌘L` |
| Open chat | `⌘⇧K` |
| Open in default IDE | `⌘⇧O` |
| Open on GitHub | `⌘⇧G` |
| Toggle terminal | ``⌃` `` |
| Side-by-side / inline | `⌘⌥1` / `⌘⌥2` |
| Focused / full file | `⌘⌥F` |
| Submit review | `⌘↩` |
| Quick open (PR or file) | `⌘P` |
| Command palette | `⌘K` |
| Find in diff | `⌘F` or `/` |
| Go to declaration (on a declaration: its usages) | `⌘`-click a name |
| Go back / forward (after ⌘-click) | `⌃⌘←` / `⌃⌘→` |
| Keyboard shortcuts overview (Help menu) | `?` or `⌘/` |

Built single-key shortcuts (active whenever no text is being edited — composer, chat, search and the terminal keep their keys): `j`/`k` next/previous file, `n`/`p` next/previous change, `.`/`,` next/previous AI finding, `v` toggle viewed, `i` AI inspector, `/` find, `?` shortcuts. Reactions on comments post to GitHub immediately on click (an explicit action, like on github.com).

## 15. Settings

- **General** — appearance (Auto / Light / Dark), agent language, comment language, app version and build, *Check for updates automatically* (§13.1).
- **Accounts** — GitHub sign-in, organizations, teams.
- **Repositories** — watched repos, path rules, local clone mapping, default IDE, default checkout target, file classification overrides, custom review prompt.
- **IDEs** — detected IDEs, paths, default IDE, Rider recent-projects cleanup.
- **AI** — agent providers (detected path and version), default provider / models / effort, multi-model reviews, max parallel agents, sharding threshold, cross-cutting pass, history context on/off, highlight style.
- **Diff** — default layout, scope, context lines, font, whitespace, color-blind palette.
- **Terminal & Tools** — shell, font size (9–24 pt, applies to open terminals at once), external terminal app, custom tools editor.
- **Repositories** (left of *Worktrees*) — *Your Repositories*: the folders searched first for the user's clones, in order (pre-filled with existing folders with typical names such as `~/Dev`, `~/dev`, `~/Projects`, `~/Code`; *Add Folder…*, *Add Typical Folders*, remove), and *Also search with Spotlight*; saved per Mac. Its own tab so it is found even when there are no worktrees.
- **Worktrees** — every worktree Sylvra created (repository, pull request, AI or IDE/terminal use, last use, changed files, whether it lives in the user's clone), per worktree *Show in Finder* and *Remove* (asks first when files were changed), *Clean Up Now*, *Show in Finder* for the storage folder, outcome of the last cleanup. The app menu has *Show Worktrees in Finder* and *Clean Up Worktrees*. Location and retention are fixed for now.
- **Notifications** — per job type; new review requests; updates on reviewed PRs.

## 16. States

- **Empty inbox**: a calm illustration (a violet clearing with a golden leaf), "Nothing to review. Enjoy the quiet." with an *Add repository…* button
- **Loading**: skeletons, never spinners in the middle of content.
- **Offline / rate-limited**: subtle banner, cached data stays usable.
- **Agent missing / not logged in**: inline guidance; AI features disabled, everything else works.
- **Errors**: human-readable message, details expandable, retry action.

## 17. Accessibility

Accessibility is **welcome but not a priority right now**. When a choice has to be made between functionality / ease of use / review workflow and accessibility, **functionality wins**.

Cheap wins we still take: standard controls with proper labels, keyboard navigation, Dynamic Type for UI chrome, +/− symbols in addition to diff colors, Reduce Motion and Increase Contrast where the system provides them for free.
