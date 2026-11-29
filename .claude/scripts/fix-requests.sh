#!/usr/bin/env bash
# Print how many times `action:fix` was added to issue <N> since a human last added an `action:*`
# label. A human's hand-back resets the count, a human's own `action:fix` counts as the first one,
# and only the pipeline's account (role `bot` in .claude/trusted-authors) adds to it. So the fix
# limit caps only automatic re-fix loops, with the same number of attempts after any hand-back.
set -euo pipefail

usage="usage: fix-requests.sh <issue-number>"
N="${1:?$usage}"
[[ "$N" =~ ^[0-9]+$ ]] || { echo "$usage" >&2; exit 2; }

bots=$(awk '$1 == "bot" { print $2 }' "$(dirname "$0")/../trusted-authors")

gh api --paginate "repos/ProZeratul/CrusaderKings3UnofficialPatch/issues/$N/timeline" \
  --jq '.[] | select(.event == "labeled" and (.label.name | startswith("action:"))) | "\(.actor.login) \(.label.name)"' |
  awk -v bots="$bots" '
    BEGIN { n = split(bots, b, "\n"); for (i = 1; i <= n; i++) bot[b[i]] = 1; count = 0 }
    $1 in bot { if ($2 == "action:fix") count++; next }
    { count = ($2 == "action:fix") ? 1 : 0 }
    END { print count }'
