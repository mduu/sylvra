#!/usr/bin/env bash
# Renders the README close-ups (light and dark) from the screenshots in docs/screenshots.
#   scripts/readme/closeups.sh      (take the screenshots first, see scripts/screenshot.sh)
# Regions: x,y,w,h in units of a 1400 px wide preview of the 2940 px captures.
set -euo pipefail
cd "$(dirname "$0")/../.."
D=docs/screenshots
TOOL=.build/closeup
[ "$TOOL" -nt scripts/readme/closeup.swift ] || swiftc -O -o "$TOOL" scripts/readme/closeup.swift

closeup() { # name h|v shot:region …
  local name=$1 layout=$2; shift 2
  for mode in light dark; do
    local suffix=""; [ "$mode" = dark ] && suffix="-dark"
    local regions=()
    for spec in "$@"; do regions+=("$D/${spec%%:*}$suffix.png:${spec#*:}"); done
    "$TOOL" "$D/closeup-$name$suffix.png" "$mode" "$layout" "${regions[@]}"
  done
  echo "closeup-$name"
}

closeup inbox h app-30-overview:0,48,210,424 app-26-repository-browser:0,48,210,424
closeup pr-at-a-glance v app-30-overview:218,62,332,398 app-30-overview:221,628,326,80
closeup new-commits v app-38-new-commits:520,52,570,112
closeup commit-by-commit h app-31-commit-by-commit:218,255,328,360 app-31-commit-by-commit:557,100,532,370
closeup check-report v app-32-check-report:398,175,608,286
closeup ai-finding v app-36-ai-box:556,268,844,66 app-36-ai-box:680,602,714,215
closeup ai-panel v app-30-overview:1100,62,298,542
closeup hints v app-43-hints:476,306,448,264
closeup hint-answers v app-44-hint-answers:1103,518,283,192
closeup ai-chat h app-33-ai-chat:640,305,442,262 app-33-ai-chat:1100,190,290,520
closeup finding-to-comment v app-37-finding-to-comment:638,420,446,425
closeup tone-check v app-21-tone-check:640,576,442,230
closeup conversation v app-35-conversation:218,188,332,482
closeup files v app-45-files:221,444,326,385
closeup compact v app-34-compact:0,0,1400,879
closeup delivery v app-50-delivery:344,55,1046,812
