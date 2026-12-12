#!/usr/bin/env bash

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/../lib/slugify.sh"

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
  : "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"
  : "${GH_TOKEN:?GH_TOKEN is required}"
  : "${GITHUB_OUTPUT:?GITHUB_OUTPUT is required}"

  local base_branch=${BASE_BRANCH:-development}
  local branch sha err

  if [[ ! ${ISSUE_NUMBER:-} =~ ^[1-9][0-9]*$ ]]; then
    echo "::error::Invalid ISSUE_NUMBER: ${ISSUE_NUMBER:-<unset>}" >&2
    exit 1
  fi

  if [[ -n ${PARENT_ISSUE:-} ]] &&
      { [[ ! $PARENT_ISSUE =~ ^[1-9][0-9]*$ ]] || [[ $PARENT_ISSUE == "$ISSUE_NUMBER" ]]; }; then
    echo "::error::Invalid PARENT_ISSUE: ${PARENT_ISSUE}" >&2
    exit 1
  fi

  local issue_state
  if issue_state=$(gh api "repos/$GITHUB_REPOSITORY/issues/$ISSUE_NUMBER" --jq '.state' 2>&1); then
    if [[ "$issue_state" != "open" ]]; then
      echo "::notice::Issue #${ISSUE_NUMBER} is no longer open; skipping branch creation."
      printf 'branch=\n' >> "$GITHUB_OUTPUT"
      return
    fi
  elif grep -q 'HTTP 404' <<<"$issue_state"; then
    echo "::notice::Issue #${ISSUE_NUMBER} was deleted before branch creation."
    printf 'branch=\n' >> "$GITHUB_OUTPUT"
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
  elif grep -q 'HTTP 422.*Reference already exists' <<<"$err"; then
    echo "::notice::Branch $branch already exists; skipping creation."
  else
    echo "$err" >&2
    exit 1
  fi

  printf 'branch=%s\n' "$branch" >> "$GITHUB_OUTPUT"
}

# Run main only when executed directly, not when sourced by tests
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
