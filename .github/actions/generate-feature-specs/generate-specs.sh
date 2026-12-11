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

if [[ -n "$PARENT" ]]; then
  AGENT="object-spec"
  PARENT_TITLE="$(gh api "repos/${REPO}/issues/${PARENT}" --jq '.title')"
  SLUG="$(slugify "$PARENT_TITLE")"
  FEATURE_DIR="issue-${PARENT}${SLUG:+-$SLUG}"
  OBJECT_DIR="${FEATURE_DIR}/objects"
  OUT_DIR="specification/features/${FEATURE_DIR}"
  OBJECT_OUT_DIR="specification/features/${OBJECT_DIR}"

  mkdir -p "$OBJECT_OUT_DIR"

  PROMPT="Write one object spec for sub-issue #${ISSUE_NUMBER} into ${OBJECT_OUT_DIR}/.yaml. Use the issue content in ${WORK}/issue.md. Parent issue is #${PARENT}. Do not overwrite existing files. Generate a unique filename based on the object type."

  echo "Creating object spec in: $OBJECT_OUT_DIR"
  echo "Prompt: $PROMPT"
  echo "Directory contents before:"
  ls -la "$OBJECT_OUT_DIR" || true

  copilot --agent "$AGENT" \
    -p "$PROMPT" \
    --add-dir "$WORK" \
    --allow-tool 'write' \
    --allow-tool 'read'

  echo "Directory contents after:"
  ls -la "$OBJECT_OUT_DIR"

  # Verify at least one .yaml file was created
  if [[ -z $(find "$OBJECT_OUT_DIR" -name '*.yaml' -type f) ]]; then
    echo "::error::No .yaml files were created in ${OBJECT_OUT_DIR}"
    exit 1
  fi

  # Verify no header.yaml was overwritten
  if [[ -f "${OUT_DIR}/header.yaml" ]]; then
    echo "::error::header.yaml was unexpectedly modified in ${OUT_DIR}"
    exit 1
  fi

else
  AGENT="feature-spec"
  FEATURE_DIR="${BRANCH#feature/}"
  OUT_DIR="specification/features/${FEATURE_DIR}"
  EXPECTED="${OUT_DIR}/header.yaml"
  PROMPT="Write the feature header spec for issue #${ISSUE_NUMBER} to ${EXPECTED}. Use the issue content in ${WORK}/issue.md. Only write that file. Do not run shell commands or validate the output."
fi

mkdir -p "$OUT_DIR"

if [[ -n "$PARENT" ]]; then
  # For object specs, we've already handled everything above
  echo "Object specs created successfully in ${OBJECT_OUT_DIR}"
else
  copilot --agent "$AGENT" \
    -p "$PROMPT" \
    --add-dir "$WORK" \
    --allow-tool 'write' \
    --allow-tool 'read'

  if [[ ! -s "$EXPECTED" ]]; then
    echo "::error::Copilot did not create ${EXPECTED}"
    exit 1
  fi
fi
