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

  FEATURE_HEADER="$PARENT"
  declare -A SEEN_ANCESTORS=()
  while true; do
    if [[ -n "${SEEN_ANCESTORS[$FEATURE_HEADER]:-}" ]]; then
      gha_error "Cycle detected in issue hierarchy at #${FEATURE_HEADER}"
      exit 1
    fi
    SEEN_ANCESTORS[$FEATURE_HEADER]=1

    if NEXT_PARENT="$(github_issue_parent "$REPO" "$FEATURE_HEADER" 2>"$ERR_FILE")"; then
      require_positive_integer "PARENT_ISSUE for #${FEATURE_HEADER}" "$NEXT_PARENT"
      if [[ "$NEXT_PARENT" == "$FEATURE_HEADER" ]]; then
        gha_error "Issue #${FEATURE_HEADER} cannot be its own parent"
        exit 1
      fi
      FEATURE_HEADER="$NEXT_PARENT"
    elif github_is_not_found "$(cat "$ERR_FILE")"; then
      break
    else
      cat "$ERR_FILE" >&2
      exit 1
    fi
  done

  if ! FEATURE_TYPE="$(github_issue_type "$REPO" "$FEATURE_HEADER" 2>"$ERR_FILE")"; then
    cat "$ERR_FILE" >&2
    exit 1
  fi
  if [[ "${FEATURE_TYPE,,}" != "feature" ]]; then
    gha_error "Parent feature header #${FEATURE_HEADER} must have issue type Feature; found '${FEATURE_TYPE:-none}'"
    exit 1
  fi
  if ! github_set_issue_type "$REPO" "$ISSUE_NUMBER" "$FEATURE_TYPE"; then
    gha_error "Could not inherit issue type '${FEATURE_TYPE}' from feature header #${FEATURE_HEADER} to #${ISSUE_NUMBER}"
    exit 1
  fi
  echo "Inherited issue type ${FEATURE_TYPE} from feature header #${FEATURE_HEADER}"

  # The trailing hyphen keeps #12 from matching #120.
  # Branch convention: feature/issue-<number>-<slug>
  REF="$(gh api "repos/${REPO}/git/matching-refs/heads/feature/issue-${PARENT}" \
    --jq "[.[] | select(.ref | test(\"^refs/heads/feature/issue-${PARENT}(-|\$)\"))] | .[0].ref // empty")"


  if [[ -z "$REF" ]]; then
    gha_error "Parent #${PARENT} has no feature branch yet"
    exit 1
  fi
  BASE="${REF#refs/heads/}"
else
  if ! ISSUE_TYPE="$(github_issue_type "$REPO" "$ISSUE_NUMBER" 2>"$ERR_FILE")"; then
    cat "$ERR_FILE" >&2
    exit 1
  fi
  if [[ "${ISSUE_TYPE,,}" != "feature" ]]; then
    gha_error "Feature header issue #${ISSUE_NUMBER} must have issue type Feature; found '${ISSUE_TYPE:-none}'"
    exit 1
  fi
fi

github_output_set parent "$PARENT"
github_output_set base "$BASE"

echo "Parent: ${PARENT:-none}; base branch: ${BASE}"
