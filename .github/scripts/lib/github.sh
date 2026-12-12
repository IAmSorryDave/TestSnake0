#!/usr/bin/env bash
# Sourced by GitHub Actions scripts. Do not execute directly.

github_is_not_found() {
  grep -q 'HTTP 404' <<<"$1"
}

github_is_reference_exists() {
  grep -q 'HTTP 422.*Reference already exists' <<<"$1"
}

github_issue_status() {
  local repo=$1 issue=$2 response
  if response=$(gh api "repos/${repo}/issues/${issue}" \
      --jq '[.state, (.state_reason // "")] | @tsv' 2>&1); then
    printf '%s' "$response"
  elif github_is_not_found "$response"; then
    printf 'deleted\t'
  else
    printf '%s\n' "$response" >&2
    return 2
  fi
}

github_issue_state() {
  gh api "repos/$1/issues/$2" --jq '.state'
}

github_issue_parent() {
  gh api "repos/$1/issues/$2/parent" --jq '.number'
}

github_issue_type() {
  gh api "repos/$1/issues/$2" --jq '.type.name // ""'
}

github_set_issue_type() {
  local repo=$1 issue=$2 issue_type=$3 error
  if error=$(gh issue edit "$issue" --repo "$repo" --type "$issue_type" 2>&1 >/dev/null); then
    return 0
  fi
  printf '%s\n' "$error" >&2
  return 1
}

github_branch_exists() {
  local repo=$1 branch=$2 response
  if response=$(gh api "repos/${repo}/git/ref/heads/${branch}" 2>&1); then
    return 0
  fi
  github_is_not_found "$response" && return 1
  printf '%s\n' "$response" >&2
  return 2
}

github_delete_branch() {
  local repo=$1 branch=$2 success_message=${3:-} error
  if error=$(gh api -X DELETE "repos/${repo}/git/refs/heads/${branch}" 2>&1 >/dev/null); then
    [[ -n "$success_message" ]] && printf '%s\n' "$success_message"
    return 0
  fi
  if github_is_not_found "$error"; then
    gha_notice "Branch ${branch} was already deleted"
    return 0
  fi
  printf '%s\n' "$error" >&2
  return 1
}

github_output_set() {
  local name=$1 value=${2:-}
  : "${GITHUB_OUTPUT:?GITHUB_OUTPUT is required}"
  printf '%s=%s\n' "$name" "$value" >> "$GITHUB_OUTPUT"
}
