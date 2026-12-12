#!/usr/bin/env bash
set -euo pipefail

: "${GH_TOKEN:?GH_TOKEN is not set}"
: "${REPO:?REPO is not set}"
: "${ISSUE_NUMBER:?ISSUE_NUMBER is not set}"
: "${ISSUE_ACTION:?ISSUE_ACTION is not set}"

if [[ ! "$ISSUE_NUMBER" =~ ^[1-9][0-9]*$ ]]; then
  echo "::error::Invalid ISSUE_NUMBER: ${ISSUE_NUMBER}" >&2
  exit 1
fi

if [[ "$ISSUE_ACTION" != "closed" && "$ISSUE_ACTION" != "deleted" ]]; then
  echo "::error::Unsupported issue action: ${ISSUE_ACTION}" >&2
  exit 1
fi

ISSUE_STATE_REASON=${ISSUE_STATE_REASON:-}

if [[ "$ISSUE_ACTION" == "closed" ]]; then
  if issue_status=$(gh api "repos/${REPO}/issues/${ISSUE_NUMBER}" \
      --jq '[.state, (.state_reason // "")] | @tsv' 2>&1); then
    IFS=$'\t' read -r current_state current_reason <<<"$issue_status"
    if [[ "$current_state" == "open" ]]; then
      echo "::notice::Issue #${ISSUE_NUMBER} was reopened before lifecycle processing; skipping stale close event."
      exit 0
    fi
    if [[ "$current_state" != "closed" ]]; then
      echo "::error::Unexpected state '${current_state}' for issue #${ISSUE_NUMBER}" >&2
      exit 1
    fi
    ISSUE_STATE_REASON=$current_reason
  elif grep -q 'HTTP 404' <<<"$issue_status"; then
    echo "::notice::Issue #${ISSUE_NUMBER} was deleted before close processing; treating it as deleted."
    ISSUE_ACTION=deleted
    ISSUE_STATE_REASON=
  else
    echo "$issue_status" >&2
    exit 1
  fi
fi

BRANCH_OUTPUT=$(gh api --paginate "repos/${REPO}/branches?per_page=100" --jq '.[].name')
mapfile -t BRANCHES <<<"$BRANCH_OUTPUT"

branch_issue_number() {
  local branch=$1
  if [[ "$branch" =~ ^feature/issue-([1-9][0-9]*)(--parent-([1-9][0-9]*))?(-[a-z0-9-]+)?$ ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  fi
}

branch_parent_number() {
  local branch=$1
  if [[ "$branch" =~ ^feature/issue-[1-9][0-9]*--parent-([1-9][0-9]*)(-[a-z0-9-]+)?$ ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  fi
}

find_issue_branch_if_present() {
  local issue=$1 branch found=""
  for branch in "${BRANCHES[@]}"; do
    if [[ "$(branch_issue_number "$branch")" == "$issue" ]]; then
      if [[ -n "$found" ]]; then
        echo "::error::More than one feature branch exists for issue #${issue}: ${found}, ${branch}" >&2
        return 2
      fi
      found=$branch
    fi
  done
  [[ -n "$found" ]] || return 1
  printf '%s' "$found"
}

find_issue_branch() {
  local issue=$1 branch status
  if branch=$(find_issue_branch_if_present "$issue"); then
    printf '%s' "$branch"
  else
    status=$?
    if [[ "$status" -eq 1 ]]; then
      echo "::error::No feature branch exists for issue #${issue}" >&2
    fi
    return "$status"
  fi
}

find_children_from_branches() {
  local parent=$1 branch child
  for branch in "${BRANCHES[@]}"; do
    child=$(branch_parent_number "$branch")
    if [[ "$child" == "$parent" ]]; then
      printf '%s\n' "$(branch_issue_number "$branch")"
    fi
  done
}

get_children_for_deletion() {
  local issue=$1 api_children branch_output child
  local -a children=()
  local -A seen=()

  api_children=$(gh api --paginate "repos/${REPO}/issues/${issue}/sub_issues?per_page=100" --jq '.[].number')
  branch_output=$(find_children_from_branches "$issue")
  if [[ -n "$api_children" ]]; then
    mapfile -t children <<<"$api_children"
  fi
  if [[ -n "$branch_output" ]]; then
    local -a branch_children=()
    mapfile -t branch_children <<<"$branch_output"
    children+=("${branch_children[@]}")
  fi

  for child in "${children[@]}"; do
    if [[ ! "$child" =~ ^[1-9][0-9]*$ ]]; then
      echo "::error::Unexpected child issue value '${child}' for #${issue}" >&2
      return 1
    fi
    if [[ -n "${seen[$child]:-}" ]]; then
      continue
    fi
    seen[$child]=1
    printf '%s\n' "$child"
  done
}

delete_issue_branches() {
  local issue=$1 reason=${2:-} child branch branch_issue error children_output
  local -a children=()

  if [[ -n "${DELETED_ISSUES[$issue]:-}" ]]; then
    return
  fi
  DELETED_ISSUES[$issue]=1

  if [[ -n "$reason" ]]; then
    close_issue "$issue" "$reason"
  fi

  if [[ -n "$reason" ]]; then
    children_output=$(get_children_for_deletion "$issue")
  else
    children_output=$(find_children_from_branches "$issue")
  fi
  if [[ -n "$children_output" ]]; then
    mapfile -t children <<<"$children_output"
  fi
  for child in "${children[@]}"; do
    [[ -n "$child" ]] || continue
    if [[ ! "$child" =~ ^[1-9][0-9]*$ ]]; then
      echo "::error::Unexpected child issue value '${child}' for #${issue}" >&2
      return 1
    fi
    delete_issue_branches "$child" "$reason"
  done

  for branch in "${BRANCHES[@]}"; do
    branch_issue=$(branch_issue_number "$branch")
    if [[ "$branch_issue" == "$issue" ]]; then
      if error=$(gh api -X DELETE "repos/${REPO}/git/refs/heads/${branch}" 2>&1 >/dev/null); then
        echo "Deleted ${branch} for issue #${issue}"
      elif grep -q 'HTTP 404' <<<"$error"; then
        echo "::notice::Branch ${branch} was already deleted"
      else
        echo "$error" >&2
        return 1
      fi
    fi
  done
}

get_parent_issue() {
  local issue=$1 parent error branch
  if parent=$(gh api "repos/${REPO}/issues/${issue}/parent" --jq '.number' 2>&1); then
    if [[ ! "$parent" =~ ^[1-9][0-9]*$ ]]; then
      echo "::error::Unexpected parent issue value '${parent}' for #${issue}" >&2
      return 1
    fi
    printf '%s' "$parent"
    return
  fi
  error=$parent
  if grep -q 'HTTP 404' <<<"$error"; then
    branch=$(find_issue_branch "$issue")
    parent=$(branch_parent_number "$branch")
    if [[ -n "$parent" ]]; then
      printf '%s' "$parent"
    fi
    return 0
  fi
  echo "$error" >&2
  return 1
}

get_children() {
  local issue=$1 children
  children=$(gh api --paginate "repos/${REPO}/issues/${issue}/sub_issues?per_page=100" --jq '.[].number')
  if [[ -z "$children" ]]; then
    find_children_from_branches "$issue"
  else
    printf '%s\n' "$children"
  fi
}

merge_branches() {
  local base=$1 head=$2 error
  if error=$(gh api -X POST "repos/${REPO}/merges" \
      -f "base=${base}" \
      -f "head=${head}" \
      -f "commit_message=Merge ${head} into ${base}" 2>&1 >/dev/null); then
    echo "Merged ${head} into ${base}"
  else
    echo "::error::Could not merge ${head} into ${base}" >&2
    echo "$error" >&2
    return 1
  fi
}

delete_issue_branch() {
  local issue=$1 branch error
  branch=$(find_issue_branch "$issue")
  if error=$(gh api -X DELETE "repos/${REPO}/git/refs/heads/${branch}" 2>&1 >/dev/null); then
    echo "Deleted ${branch} after rolling up issue #${issue}"
  elif grep -q 'HTTP 404' <<<"$error"; then
    echo "::notice::Branch ${branch} was already deleted"
  else
    echo "$error" >&2
    return 1
  fi
}

close_issue() {
  local issue=$1 reason=${2:-completed} state error
  state=$(gh api "repos/${REPO}/issues/${issue}" --jq '.state')
  if [[ "$state" == "closed" ]]; then
    return
  fi
  if [[ "$state" != "open" ]]; then
    echo "::error::Unexpected state '${state}' for issue #${issue}" >&2
    return 1
  fi

  if error=$(gh api -X PATCH "repos/${REPO}/issues/${issue}" \
      -f state=closed \
      -f "state_reason=${reason}" 2>&1 >/dev/null); then
    echo "Closed sub-issue #${issue} with reason ${reason}"
  else
    echo "::error::Could not close sub-issue #${issue}" >&2
    echo "$error" >&2
    return 1
  fi
}

roll_up_issue() {
  local issue=$1 parent_branch child child_branch child_output
  local -a children=()

  if [[ -n "${ROLLED_UP[$issue]:-}" ]]; then
    echo "::error::Cycle detected in issue hierarchy at #${issue}" >&2
    return 1
  fi
  ROLLED_UP[$issue]=1
  parent_branch=$(find_issue_branch "$issue")
  child_output=$(get_children "$issue")
  if [[ -n "$child_output" ]]; then
    mapfile -t children <<<"$child_output"
  fi

  for child in "${children[@]}"; do
    [[ -n "$child" ]] || continue
    if [[ ! "$child" =~ ^[1-9][0-9]*$ ]]; then
      echo "::error::Unexpected child issue value '${child}' for #${issue}" >&2
      return 1
    fi

    if child_branch=$(find_issue_branch_if_present "$child"); then
      roll_up_issue "$child"
    else
      local branch_status=$?
      if [[ "$branch_status" -ne 1 ]]; then
        return "$branch_status"
      fi
      local child_state
      child_state=$(gh api "repos/${REPO}/issues/${child}" --jq '.state')
      if [[ "$child_state" == "closed" ]]; then
        echo "::notice::Skipping closed sub-issue #${child}; its feature branch was already rolled up and deleted"
        continue
      fi
      echo "::error::No feature branch exists for open sub-issue #${child}" >&2
      return 1
    fi

    merge_branches "$parent_branch" "$child_branch"
    close_issue "$child"
    delete_issue_branch "$child"
  done
}

feature_header_is_closed() {
  local root_branch=$1 feature_dir content error
  feature_dir=${root_branch#feature/}
  if content=$(gh api "repos/${REPO}/contents/specification/features/${feature_dir}/header.yaml" \
      -f "ref=${root_branch}" --jq '.content' 2>&1); then
    if ! content=$(printf '%s' "$content" | base64 --decode); then
      echo "::error::Could not decode feature header for ${root_branch}" >&2
      return 2
    fi
  else
    error=$content
    if grep -q 'HTTP 404' <<<"$error"; then
      echo "::notice::Feature header not found for ${root_branch}; skipping merge into development"
      return 1
    fi
    echo "$error" >&2
    return 2
  fi

  awk '
    /^feature:[[:space:]]*$/ { in_feature = 1; next }
    in_feature && /^[^[:space:]#]/ { in_feature = 0 }
    in_feature && /^  status:[[:space:]]*["\047]?closed["\047]?[[:space:]]*(#.*)?$/ { found = 1 }
    END { exit !found }
  ' <<<"$content"
}

if [[ "$ISSUE_ACTION" == "deleted" ||
    ( "$ISSUE_ACTION" == "closed" &&
      ( "$ISSUE_STATE_REASON" == "not_planned" || "$ISSUE_STATE_REASON" == "duplicate" ) ) ]]; then
  declare -A DELETED_ISSUES=()
  if [[ "$ISSUE_ACTION" == "closed" ]]; then
    echo "Treating issue #${ISSUE_NUMBER} closed as ${ISSUE_STATE_REASON} like a deletion"
  fi
  delete_issue_branches "$ISSUE_NUMBER" "$ISSUE_STATE_REASON"
  exit
fi

declare -A ROLLED_UP=()
if ISSUE_BRANCH=$(find_issue_branch_if_present "$ISSUE_NUMBER"); then
  :
else
  BRANCH_STATUS=$?
  if [[ "$BRANCH_STATUS" -ne 1 ]]; then
    exit "$BRANCH_STATUS"
  fi
  ISSUE_STATE=$(gh api "repos/${REPO}/issues/${ISSUE_NUMBER}" --jq '.state')
  if [[ "$ISSUE_STATE" == "closed" ]]; then
    echo "::notice::Issue #${ISSUE_NUMBER} is closed and its feature branch was already rolled up"
    exit 0
  fi
  echo "::error::No feature branch exists for open issue #${ISSUE_NUMBER}" >&2
  exit 1
fi
ROOT_ISSUE=$ISSUE_NUMBER
declare -A SEEN_ANCESTORS=()
while true; do
  if [[ -n "${SEEN_ANCESTORS[$ROOT_ISSUE]:-}" ]]; then
    echo "::error::Cycle detected in issue hierarchy at #${ROOT_ISSUE}" >&2
    exit 1
  fi
  SEEN_ANCESTORS[$ROOT_ISSUE]=1
  PARENT_ISSUE=$(get_parent_issue "$ROOT_ISSUE")
  [[ -n "$PARENT_ISSUE" ]] || break
  ROOT_ISSUE=$PARENT_ISSUE
done

ROOT_BRANCH=$(find_issue_branch "$ROOT_ISSUE")
if [[ "$ISSUE_NUMBER" == "$ROOT_ISSUE" ]] || feature_header_is_closed "$ROOT_BRANCH"; then
  roll_up_issue "$ROOT_ISSUE"
  merge_branches development "$ROOT_BRANCH"
  delete_issue_branch "$ROOT_ISSUE"
else
  HEADER_STATUS=$?
  if [[ "$HEADER_STATUS" -eq 2 ]]; then
    exit 1
  fi

  roll_up_issue "$ISSUE_NUMBER"
  CURRENT_ISSUE=$ISSUE_NUMBER
  CURRENT_BRANCH=$ISSUE_BRANCH
  while [[ "$CURRENT_ISSUE" != "$ROOT_ISSUE" ]]; do
    PARENT_ISSUE=$(get_parent_issue "$CURRENT_ISSUE")
    if [[ -z "$PARENT_ISSUE" ]]; then
      echo "::error::Issue #${CURRENT_ISSUE} lost its parent while rolling up" >&2
      exit 1
    fi
    PARENT_BRANCH=$(find_issue_branch "$PARENT_ISSUE")
    merge_branches "$PARENT_BRANCH" "$CURRENT_BRANCH"
    CURRENT_ISSUE=$PARENT_ISSUE
    CURRENT_BRANCH=$PARENT_BRANCH
  done
fi

if [[ "$ISSUE_NUMBER" != "$ROOT_ISSUE" ]]; then
  delete_issue_branch "$ISSUE_NUMBER"
fi
