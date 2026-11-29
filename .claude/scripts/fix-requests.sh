#!/usr/bin/env bash
# Print how many times the pipeline (a bot account) added `action:fix` to issue <N> since a human last
# added it. A human hand-back resets the count, so the fix limit caps only automatic re-fix loops.
set -euo pipefail

usage="usage: fix-requests.sh <issue-number>"
N="${1:?$usage}"
[[ "$N" =~ ^[0-9]+$ ]] || { echo "$usage" >&2; exit 2; }

gh api --paginate "repos/ProZeratul/CrusaderKings3UnofficialPatch/issues/$N/timeline" \
  --jq '.[] | select(.event == "labeled" and .label.name == "action:fix") | .actor.login' |
  awk '/\[bot\]$/ { n++; next } { n = 0 } END { print n + 0 }'
