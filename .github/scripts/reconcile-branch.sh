#!/usr/bin/env bash
set -euo pipefail

: "${GH_TOKEN:?GH_TOKEN is required}"
: "${REPO:?REPO is required}"
: "${ISSUE_NUMBER:?ISSUE_NUMBER is required}"
: "${BRANCH:?BRANCH is required}"

branch_exists() {
  local response
  if response=$(gh api "repos/${REPO}/git/ref/heads/${BRANCH}" 2>&1); then
    return 0
  fi

  if grep -q 'HTTP 404' <<<"$response"; then
    return 1
  fi
  echo "$response" >&2
  return 2
}

issue_status() {
  local issue=$1 response
  if response=$(gh api "repos/${REPO}/issues/${issue}" \
      --jq '[.state, (.state_reason // "")] | @tsv' 2>&1); then
    printf '%s' "$response"
  elif grep -q 'HTTP 404' <<<"$response"; then
    printf 'deleted\t'
  else
    echo "$response" >&2
    return 2
  fi
}

should_delete_branch() {
  local issue=$1 response state reason status
  response=$(issue_status "$issue") || return $?
  IFS=$'\t' read -r state reason <<<"$response"

  if [[ "$state" == "deleted" ||
      ( "$state" == "closed" &&
        ( "$reason" == "not_planned" || "$reason" == "duplicate" ) ) ]]; then
    return 0
  fi

  if [[ "$state" == "closed" && "$reason" == "completed" ]]; then
    if branch_exists; then
      echo "::error::Issue #${issue} closed while branch generation was running; branch retained for lifecycle processing." >&2
      return 2
    else
      status=$?
      [[ "$status" -eq 1 ]] || return "$status"
    fi
  fi
  return 1
}

delete_branch() {
  local error
  if error=$(gh api -X DELETE "repos/${REPO}/git/refs/heads/${BRANCH}" 2>&1 >/dev/null); then
    echo "Deleted ${BRANCH} after issue state changed during branch generation"
  elif grep -q 'HTTP 404' <<<"$error"; then
    echo "::notice::Branch ${BRANCH} was already deleted"
  else
    echo "$error" >&2
    return 1
  fi
}

if should_delete_branch "$ISSUE_NUMBER"; then
  delete_branch
  exit
else
  status=$?
  [[ "$status" -eq 1 ]] || exit "$status"
fi

if [[ -n "${PARENT_ISSUE:-}" ]]; then
  if should_delete_branch "$PARENT_ISSUE"; then
    delete_branch
    exit
  else
    status=$?
    [[ "$status" -eq 1 ]] || exit "$status"
  fi
fi
