#!/usr/bin/env bash
set -euo pipefail

: "${GH_TOKEN:?GH_TOKEN is not set}"
: "${REPO:?REPO is not set}" "${ISSUE_NUMBER:?ISSUE_NUMBER is not set}" "${GITHUB_OUTPUT:?GITHUB_OUTPUT is not set}"
DEFAULT_BASE="${DEFAULT_BASE:-development}"

ERR_FILE="$(mktemp)"
trap 'rm -f "$ERR_FILE"' EXIT

# Prints the parent issue number, or nothing if the issue has no parent.
# GitHub returns HTTP 404 when no parent is linked yet, so retry briefly
# to cover the delay between issue creation and sub-issue linking.
find_parent() {
  local attempt candidate
  for attempt in 1 2 3 4 5; do
    if candidate="$(gh api "repos/${REPO}/issues/${ISSUE_NUMBER}/parent" --jq '.number' 2>"$ERR_FILE")"; then
      printf '%s' "$candidate"
      return 0
    fi
    if grep -q 'HTTP 404' "$ERR_FILE"; then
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
  if ! [[ "$PARENT" =~ ^[0-9]+$ ]]; then
    echo "::error::Unexpected parent value '${PARENT}'"
    exit 1
  fi

  # The trailing hyphen keeps #12 from matching #120.
    # Branch convention: feature/issue-<number>-<slug>
  REF="$(gh api "repos/${REPO}/git/matching-refs/heads/feature/issue-${PARENT}" \
    --jq "[.[] | select(.ref | test(\"^refs/heads/feature/issue-${PARENT}(-|\$)\"))] | .[0].ref // empty")"


  if [[ -z "$REF" ]]; then
    echo "::error::Parent #${PARENT} has no feature branch yet"
    exit 1
  fi
  BASE="${REF#refs/heads/}"
fi

{
  echo "parent=${PARENT}"
  echo "base=${BASE}"
} >> "$GITHUB_OUTPUT"

echo "Parent: ${PARENT:-none}; base branch: ${BASE}"
