#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$SCRIPT_DIR/lib/log.sh"
source "$SCRIPT_DIR/lib/validation.sh"
source "$SCRIPT_DIR/lib/github.sh"

require_env GH_TOKEN
require_env REPO
require_env ISSUE_NUMBER
require_env GITHUB_OUTPUT
DEFAULT_BASE="${DEFAULT_BASE:-development}"

ERR_FILE="$(mktemp)"
trap 'rm -f "$ERR_FILE"' EXIT

# Prints the parent issue number, or nothing if the issue has no parent.
# GitHub returns HTTP 404 when no parent is linked yet, so retry briefly
# to cover the delay between issue creation and sub-issue linking.
find_parent() {
  local attempt candidate
  for attempt in 1 2 3 4 5; do
    if candidate="$(github_issue_parent "$REPO" "$ISSUE_NUMBER" 2>"$ERR_FILE")"; then
      printf '%s' "$candidate"
      return 0
    fi
    if github_is_not_found "$(cat "$ERR_FILE")"; then
      sleep 5
      continue
    fi
    cat "$ERR_FILE" >&2
    return 1
  done
  return 0
}

PARENT="$(find_parent)"
BASE="$DEFAULT_BASE"

if [[ -n "$PARENT" ]]; then
  require_positive_integer PARENT "$PARENT"

  # The trailing hyphen keeps #12 from matching #120.
    # Branch convention: feature/issue-<number>-<slug>
  REF="$(gh api "repos/${REPO}/git/matching-refs/heads/feature/issue-${PARENT}" \
    --jq "[.[] | select(.ref | test(\"^refs/heads/feature/issue-${PARENT}(-|\$)\"))] | .[0].ref // empty")"


  if [[ -z "$REF" ]]; then
    gha_error "Parent #${PARENT} has no feature branch yet"
    exit 1
  fi
  BASE="${REF#refs/heads/}"
fi

github_output_set parent "$PARENT"
github_output_set base "$BASE"

echo "Parent: ${PARENT:-none}; base branch: ${BASE}"
