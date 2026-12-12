#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$SCRIPT_DIR/lib/log.sh"
source "$SCRIPT_DIR/lib/validation.sh"
source "$SCRIPT_DIR/lib/github.sh"
source "$SCRIPT_DIR/lib/slugify.sh"

build_branch_name() {
  local number=$1 title=${2:-} parent=${3:-} slug
  slug=$(slugify "$title")
  if [[ -n "$parent" ]]; then
    printf 'feature/issue-%s--parent-%s' "$number" "$parent"
    if [[ -n "$slug" ]]; then
      printf -- '-%s' "$slug"
    fi
    return
  fi
  if [[ -n $slug ]]; then
    printf 'feature/issue-%s-%s' "$number" "$slug"
  else
    printf 'feature/issue-%s' "$number"
  fi
}

main() {
  require_env GITHUB_REPOSITORY
  require_env GH_TOKEN
  require_env GITHUB_OUTPUT

  local base_branch=${BASE_BRANCH:-development}
  local branch sha err

  require_positive_integer ISSUE_NUMBER "${ISSUE_NUMBER:-}"
  if [[ -n ${PARENT_ISSUE:-} ]]; then
    require_positive_integer PARENT_ISSUE "$PARENT_ISSUE"
  fi

  if [[ -n ${PARENT_ISSUE:-} && "$PARENT_ISSUE" == "$ISSUE_NUMBER" ]]; then
    gha_error "Invalid PARENT_ISSUE: $PARENT_ISSUE"
    exit 1
  fi

  local issue_state
  if issue_state=$(github_issue_state "$GITHUB_REPOSITORY" "$ISSUE_NUMBER" 2>&1); then
    if [[ "$issue_state" != "open" ]]; then
      gha_notice "Issue #${ISSUE_NUMBER} is no longer open; skipping branch creation."
      github_output_set branch
      return
    fi
  elif github_is_not_found "$issue_state"; then
    gha_notice "Issue #${ISSUE_NUMBER} was deleted before branch creation."
    github_output_set branch
    return
  else
    echo "$issue_state" >&2
    return 1
  fi

  branch=$(build_branch_name "$ISSUE_NUMBER" "${ISSUE_TITLE:-}" "${PARENT_ISSUE:-}")

  sha=$(gh api "repos/$GITHUB_REPOSITORY/git/ref/heads/$base_branch" --jq '.object.sha')

  # gh writes API errors to stderr; capture them and discard stdout
  if err=$(gh api -X POST "repos/$GITHUB_REPOSITORY/git/refs" \
        -f ref="refs/heads/$branch" -f sha="$sha" 2>&1 >/dev/null); then
    echo "Created $branch from $base_branch"
  elif github_is_reference_exists "$err"; then
    gha_notice "Branch $branch already exists; skipping creation."
  else
    echo "$err" >&2
    exit 1
  fi

  github_output_set branch "$branch"
}

# Run main only when executed directly, not when sourced by tests
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
