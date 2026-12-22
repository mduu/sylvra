#!/usr/bin/env bash
# Publishes the DMG built by scripts/release.sh as a GitHub Release (tag v<version>). The notes: install steps,
# what changed for the user (from --notes, written from the user's point of view), and the commits since the
# previous release, folded. Prints the notes as GitHub stored them. Run it only when you want colleagues to get
# this version.
#
#   scripts/publish.sh --notes whats-new.md             # publish with user-facing notes
#   scripts/publish.sh --notes whats-new.md --draft     # create a draft release to review on GitHub first
#
# Download link for others: https://github.com/mduu/sylvra/releases/latest
set -euo pipefail
cd "$(dirname "$0")/.."

DRAFT=()
WHATS_NEW=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --draft) DRAFT=(--draft) ;;
    --notes) WHATS_NEW=${2:?--notes needs a file}; shift ;;
    *) echo "Unknown option $1" >&2; exit 1 ;;
  esac
  shift
done
[[ -z "$WHATS_NEW" || -s "$WHATS_NEW" ]] || { echo "$WHATS_NEW is missing or empty." >&2; exit 1; }

DMG=$(ls .build/release/Sylvra-*.dmg 2>/dev/null | head -1 || true)
[[ -n "$DMG" ]] || { echo "No DMG in .build/release — run scripts/release.sh first." >&2; exit 1; }
VERSION=$(basename "$DMG" .dmg | sed 's/^Sylvra-//')
TAG="v$VERSION"

# The DMG must be the build of the checked-out version (not one left over from an earlier build).
HEAD_VERSION=$(git show HEAD:Sylvra.xcodeproj/project.pbxproj | grep -m1 'MARKETING_VERSION = ' | sed -E 's/.*= ([^;]+);/\1/')
[[ "$VERSION" == "$HEAD_VERSION" ]] || {
  echo "$DMG is version $VERSION, but HEAD is $HEAD_VERSION — run scripts/release.sh first." >&2
  exit 1
}

xcrun stapler validate "$DMG" >/dev/null || { echo "$DMG is not notarized." >&2; exit 1; }
[[ -z "$(git status --porcelain --untracked-files=no)" ]] || { echo "Commit your changes first." >&2; exit 1; }
git fetch --quiet --tags origin
[[ "$(git rev-parse HEAD)" == "$(git rev-parse '@{u}')" ]] || { echo "Push main first." >&2; exit 1; }
if gh release view "$TAG" >/dev/null 2>&1; then echo "Release $TAG exists already." >&2; exit 1; fi

PREVIOUS=$(git describe --tags --abbrev=0 --match 'v[0-9]*' HEAD 2>/dev/null || true)
RANGE=${PREVIOUS:+$PREVIOUS..}HEAD
NOTES=$(mktemp)
trap 'rm -f "$NOTES"' EXIT
{
  echo "## Install"
  echo
  echo "Download **Sylvra-$VERSION.dmg**, open it and drag Sylvra into Applications."
  echo "Needs the [GitHub CLI](https://cli.github.com) (\`gh auth login\`); the AI features need [Claude Code](https://docs.claude.com/en/docs/claude-code)."
  echo
  if [[ -n "$WHATS_NEW" ]]; then
    echo "## What's new"
    echo
    cat "$WHATS_NEW"
    echo
  fi
  if [[ -n "$PREVIOUS" ]]; then
    echo "<details><summary>Commits since $PREVIOUS</summary>"
    echo
    git log --no-merges --format='- %s' "$RANGE" | grep -v -E '^- (Bump (version|build number)|README:)' || true
    echo
    echo "</details>"
  else
    echo "First published release. See the [README](https://github.com/mduu/sylvra#readme) for what Sylvra does."
  fi
} > "$NOTES"

git tag -a "$TAG" -m "Sylvra $VERSION"
git push --quiet origin "$TAG"
gh release create "$TAG" "$DMG" --title "Sylvra $VERSION" --notes-file "$NOTES" ${DRAFT[@]+"${DRAFT[@]}"}
echo "✅ https://github.com/mduu/sylvra/releases/tag/$TAG"
echo
echo "----- Release notes as published -----"
gh release view "$TAG" --json body --jq .body
