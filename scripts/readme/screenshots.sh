#!/usr/bin/env bash
# Takes the demo screenshots the README close-ups are cut from (light and dark), then run closeups.sh.
#   scripts/readme/screenshots.sh            all of them
#   scripts/readme/screenshots.sh "30 45"    only these numbers
# Builds once; each capture launches the demo app and waits until the shown state has settled.
set -uo pipefail
cd "$(dirname "$0")/../.."

PR="--select=acme/billing#1234"
W=--window-layout=wide
only="${1:-}"

# The same build screenshot.sh makes, once for all captures.
xcodebuild -project Sylvra.xcodeproj -scheme Sylvra -destination 'platform=macOS' \
  -derivedDataPath "${SYLVRA_DERIVED_DATA:-$PWD/.build/DerivedData}" -skipPackagePluginValidation build \
  CODE_SIGNING_ALLOWED=NO -quiet 2>&1 | grep -v appintents
export SYLVRA_SKIP_BUILD=1

shot() { # name delay args...
  local name=$1 delay=$2
  shift 2
  for mode in dark light; do
    local suffix=""
    [[ $mode == dark ]] && suffix="-dark"
    for _ in 1 2; do
      # Defaults pairs first: Cocoa reads arguments in pairs, so after a lone flag a value would be taken for a
      # file to open, and the app would start without a window.
      SYLVRA_SCREENSHOT_DELAY=$delay scripts/screenshot.sh "$name$suffix" \
        -aiSummaryExpanded NO -aiReadingOrderExpanded NO --demo "$@" --appearance=$mode \
        >/dev/null 2>&1 && break
    done
    echo "$name$suffix $?"
  done
}
want() { [[ -z "$only" || " $only " == *" $1 "* ]]; }

want 30 && shot app-30-overview 25 $PR --run-ai-review $W
want 36 && shot app-36-ai-box 25 $PR --run-ai-review --layout=inline --focus --no-inspector $W
want 37 && shot app-37-finding-to-comment 30 $PR --run-ai-review --turn-into-comment $W
want 33 && shot app-33-ai-chat 30 $PR "--ask=What could break with rounding per line item?" $W
want 21 && shot app-21-tone-check 8 $PR "--compose=Sources/Billing/InvoiceService.swift:9" \
  "--draft=This is obviously wrong, you always round too early." $W
want 31 && shot app-31-commit-by-commit 8 $PR --commit=2 $W
want 32 && shot app-32-check-report 8 $PR --open-check $W
want 35 && shot app-35-conversation 8 $PR --tab=comments $W
want 26 && shot app-26-repository-browser 10 --repository=billing $PR $W
want 38 && shot app-38-new-commits 14 $PR --new-commits $W
want 43 && shot app-43-hints 8 $PR "--hint=Could this be done with fewer changed files?" --edit-hints $W
want 44 && shot app-44-hint-answers 25 $PR "--hint=Could this be done with fewer changed files?" --run-ai-review \
  --ai-tab=findings $W
want 45 && shot app-45-files 8 $PR --tab=files $W
want 34 && shot app-34-compact 8 $PR --window-layout=compact
want 50 && shot app-50-delivery 20 --select=acme/billing#812 --check-delivery --no-inspector --window-layout=focus
echo DONE
