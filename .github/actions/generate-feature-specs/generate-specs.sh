#!/usr/bin/env bash

set -euo pipefail

: "${GH_TOKEN:?GH_TOKEN is not set. Pass github.token as the gh-token input.}"
: "${ISSUE_NUMBER:?}" "${ISSUE_TITLE:?}" "${BRANCH:?}" "${REPO:?}"
ISSUE_BODY="${ISSUE_BODY:-}"

if [[ "$BRANCH" != feature/* ]]; then
  echo "::error::Expected a feature/* branch, got '${BRANCH}'"
  exit 1
fi

source "$(dirname "${BASH_SOURCE[0]}")/../lib/slugify.sh"

WORK="${RUNNER_TEMP:?}/copilot"
mkdir -p "$WORK"
printf '# %s\n\n%s\n' "$ISSUE_TITLE" "$ISSUE_BODY" > "$WORK/issue.md"

PARENT=""
if CANDIDATE="$(gh api "repos/${REPO}/issues/${ISSUE_NUMBER}/parent" --jq '.number' 2>/dev/null)" \
   && [[ "$CANDIDATE" =~ ^[0-9]+$ ]]; then
  PARENT="$CANDIDATE"
fi

EXPECTED=""
if [[ -n "$PARENT" ]]; then
  AGENT="object-spec"
  PARENT_TITLE="$(gh api "repos/${REPO}/issues/${PARENT}" --jq '.title')"
  SLUG="$(slugify "$PARENT_TITLE")"
  FEATURE_DIR="issue-${PARENT}${SLUG:+-$SLUG}"
  OUT_DIR="specification/features/${FEATURE_DIR}/objects"
  PROMPT="Write one object spec for sub-issue #${ISSUE_NUMBER} into ${OUT_DIR}/. Use the issue content in ${WORK}/issue.md. Parent issue is #${PARENT}."
else
  AGENT="feature-spec"
  FEATURE_DIR="${BRANCH#feature/}"
  OUT_DIR="specification/features/${FEATURE_DIR}"
  EXPECTED="${OUT_DIR}/header.yaml"
  PROMPT="Write the feature header spec for issue #${ISSUE_NUMBER} to ${EXPECTED}. Use the issue content in ${WORK}/issue.md. Only write that file. Do not run shell commands or validate the output."
fi

mkdir -p "$OUT_DIR"

copilot --agent "$AGENT" \
  -p "$PROMPT" \
  --add-dir "$WORK" \
  --allow-tool 'write' \
  --allow-tool 'read'

if [[ -n "$EXPECTED" ]]; then
  if [[ ! -s "$EXPECTED" ]]; then
    echo "::error::Copilot did not create ${EXPECTED}"
    exit 1
  fi
elif [[ -z "$(git status --porcelain -- "$OUT_DIR")" ]]; then
  echo "::error::Copilot wrote no object specs under ${OUT_DIR}"
  exit 1
fi
