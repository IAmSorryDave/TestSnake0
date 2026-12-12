#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$SCRIPT_DIR/lib/log.sh"
source "$SCRIPT_DIR/lib/validation.sh"
source "$SCRIPT_DIR/lib/github.sh"

require_env GH_TOKEN
require_env REPO
require_env ISSUE_NUMBER
require_env BRANCH
require_positive_integer ISSUE_NUMBER "$ISSUE_NUMBER"

branch_exists() {
  github_branch_exists "$REPO" "$BRANCH"
}

issue_status() {
  github_issue_status "$REPO" "$1"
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
      gha_error "Issue #${issue} closed while branch generation was running; branch retained for lifecycle processing."
      return 2
    else
      status=$?
      [[ "$status" -eq 1 ]] || return "$status"
    fi
  fi
  return 1
}

delete_branch() {
  github_delete_branch "$REPO" "$BRANCH" \
    "Deleted ${BRANCH} after issue state changed during branch generation"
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
