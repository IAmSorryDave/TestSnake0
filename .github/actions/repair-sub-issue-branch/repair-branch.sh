#!/usr/bin/env bash
set -euo pipefail

: "${GH_TOKEN:?GH_TOKEN is required}"
: "${REPO:?REPO is required}"
: "${PARENT_BASE:?PARENT_BASE is required}"
: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is required}"

if [[ ! ${ISSUE_NUMBER:-} =~ ^[1-9][0-9]*$ ]]; then
  echo "::error::Invalid ISSUE_NUMBER: ${ISSUE_NUMBER:-<unset>}" >&2
  exit 1
fi

set_result() {
  printf 'result=%s\n' "$1" >> "$GITHUB_OUTPUT"
}

# Prints the feature branch for this issue number, or nothing.
# The trailing (-|$) keeps issue 12 from matching issue 120.
find_branch() {
  gh api "repos/$REPO/git/matching-refs/heads/feature/issue-$ISSUE_NUMBER" \
    | jq -r --arg n "$ISSUE_NUMBER" \
        '[.[].ref | select(test("^refs/heads/feature/issue-\($n)(-|$)"))] | .[0] // empty' \
    | sed 's#^refs/heads/##'
}

main() {
  local branch ahead behind

  branch=$(find_branch)
  if [[ -z $branch ]]; then
    echo "No feature branch for #$ISSUE_NUMBER; nothing to repair."
    set_result none
    return 0
  fi

  # ahead_by: branch commits not on the parent.
  # behind_by: parent commits not on the branch.
  read -r ahead behind < <(gh api "repos/$REPO/compare/$PARENT_BASE...$branch" \
    --jq '"\(.ahead_by) \(.behind_by)"')

  if (( behind == 0 )); then
    echo "$branch already contains $PARENT_BASE; leaving it alone."
    set_result kept
    return 0
  fi

  if (( ahead > 0 )); then
    echo "::error::$branch has $ahead commit(s) and is not based on $PARENT_BASE. Rebase it manually instead of deleting it: git rebase --onto $PARENT_BASE <old-base> $branch" >&2
    exit 1
  fi

  gh api -X DELETE "repos/$REPO/git/refs/heads/$branch" >/dev/null
  echo "Deleted $branch so it can be recreated from $PARENT_BASE."
  set_result recreated
}

# Run main only when executed directly, not when sourced by tests
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
