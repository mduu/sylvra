---
name: publish-release
description: Publish a Sylvra build as a GitHub Release so colleagues can download it (tag v<version>, upload the notarized DMG). Only when the user explicitly asks to release/publish a build ("/publish-release", "release das", "auf GitHub veröffentlichen").
---

# Publish a release on GitHub

Publishing is outward-facing: only on the user's explicit request (AGENTS.md: never post to GitHub without an explicit user action).

1. **Which build**: the version in `Sylvra.xcodeproj/project.pbxproj` at `HEAD`. A notarized `.build/release/Sylvra-<that version>.dmg` must exist (`xcrun stapler validate`); `publish.sh` refuses a DMG whose version differs from HEAD. If it is missing or for another version (e.g. on another Mac), build it first with the `new-version` steps 3 (no bump unless HEAD has unreleased changes after the last bump — then ask).
2. **Preconditions** (the script checks them too): working tree committed, `main` pushed, no release `v<version>` yet, `gh auth status` logged in.
3. **Write the notes** — what changed for the user, not a list of commits. Read the commits since the last tag (`git log --no-merges $(git describe --tags --abbrev=0 --match 'v[0-9]*')..HEAD`) and their diffs where a subject doesn't say what the user sees. Write a Markdown list into a scratch file (not in the repo):
   - One bullet per change a user notices, grouped under **New**, **Improved** and **Fixed** (leave out empty groups). Start each bullet with where it is in the app (*Delivery*, *Diff*, *AI review*, *Settings › AI*), then what the user can do now or what works differently. Name buttons, settings and menu items exactly as the app shows them.
   - Merge commits that belong to one change; leave out what users don't see (refactoring, tests, lint, CI, specs, scripts, version bumps, screenshots). README-only changes: one bullet at most, only if worth knowing.
   - A setting that is off by default says so; a behavior that changed says what was before.
   - Plain English (ASD-STE100: short sentences, active voice, one fact per sentence). No marketing words.
4. **Publish**: `scripts/publish.sh --notes <file>` — add `--draft` when the user wants to review it on GitHub first. It tags `v<version>`, pushes the tag and creates the release with install steps, *What's new* from the file, and the commits since the previous tag folded below. It prints the notes as GitHub stored them.
5. **Report** the release URL, the download link for colleagues (https://github.com/mduu/sylvra/releases/latest), and the *What's new* part of the published notes verbatim (from the script's output, not your file), so the user can check it right away.
