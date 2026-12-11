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

PARENT="${PARENT_ISSUE:-}"
if [[ -n "$PARENT" && ! "$PARENT" =~ ^[0-9]+$ ]]; then
  echo "::error::Unexpected parent issue value '${PARENT}'"
  exit 1
fi

if [[ -n "$PARENT" ]]; then
  AGENT="object-spec"
  ROOT_ISSUE="$PARENT"
  while true; do
    if NEXT_PARENT="$(gh api "repos/${REPO}/issues/${ROOT_ISSUE}/parent" --jq '.number' 2>"$WORK/parent-error.txt")"; then
      if [[ ! "$NEXT_PARENT" =~ ^[0-9]+$ ]]; then
        echo "::error::Unexpected parent issue value '${NEXT_PARENT}' for #${ROOT_ISSUE}"
        exit 1
      fi
      if [[ "$NEXT_PARENT" == "$ROOT_ISSUE" ]]; then
        echo "::error::Issue #${ROOT_ISSUE} cannot be its own parent"
        exit 1
      fi
      ROOT_ISSUE="$NEXT_PARENT"
    elif grep -q 'HTTP 404' "$WORK/parent-error.txt"; then
      break
    else
      cat "$WORK/parent-error.txt" >&2
      exit 1
    fi
  done

  ROOT_TITLE="$(gh api "repos/${REPO}/issues/${ROOT_ISSUE}" --jq '.title')"
  SLUG="$(slugify "$ROOT_TITLE")"
  FEATURE_DIR="issue-${ROOT_ISSUE}${SLUG:+-$SLUG}"
  OBJECT_DIR="${FEATURE_DIR}/objects"
  OUT_DIR="specification/features/${FEATURE_DIR}"
  OBJECT_OUT_DIR="specification/features/${OBJECT_DIR}"
  HEADER="${OUT_DIR}/header.yaml"

  mkdir -p "$OBJECT_OUT_DIR"
  if [[ -f "$HEADER" ]]; then
    cp "$HEADER" "$WORK/header.yaml.before"
  fi
  find "$OBJECT_OUT_DIR" -type f -name '*.yaml' ! -name '.*' -printf '%P\n' | sort \
    > "$WORK/object-files-before.txt"

  PROMPT="Write exactly one YAML spec for the Python module (*.py file) described by sub-issue #${ISSUE_NUMBER} as a new, non-hidden .yaml file directly in ${OBJECT_OUT_DIR}. Name the YAML file after the module filename, without the .py extension. Use the issue content in ${WORK}/issue.md. Its containing feature is #${ROOT_ISSUE} in ${FEATURE_DIR}; record that as parent_feature. Its immediate parent issue is #${PARENT}; record that as parent_issue. Inspect existing specs in ${OBJECT_OUT_DIR} for direct-child modules (parent_issue: ${ISSUE_NUMBER}) and carry their imports into this module's imports list, preserving each original from_module and recording the direct child's module as inherited_from. Do not overwrite existing files."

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

  find "$OBJECT_OUT_DIR" -type f -name '*.yaml' ! -name '.*' -printf '%P\n' | sort \
    > "$WORK/object-files-after.txt"
  NEW_FILES="$(comm -13 "$WORK/object-files-before.txt" "$WORK/object-files-after.txt")"

  if [[ -z "$NEW_FILES" ]]; then
    echo "::error::No new named .yaml file was created in ${OBJECT_OUT_DIR}"
    exit 1
  fi
  if [[ "$NEW_FILES" == *$'\n'* ]]; then
    echo "::error::More than one new .yaml file was created in ${OBJECT_OUT_DIR}: ${NEW_FILES}"
    exit 1
  fi
  if [[ ! -s "${OBJECT_OUT_DIR}/${NEW_FILES}" ]]; then
    echo "::error::The new object spec ${OBJECT_OUT_DIR}/${NEW_FILES} is empty"
    exit 1
  fi

  # Verify the existing feature header was not changed by the object-spec agent.
  if [[ -f "$WORK/header.yaml.before" ]]; then
    if [[ ! -f "$HEADER" ]] || ! cmp -s "$WORK/header.yaml.before" "$HEADER"; then
      echo "::error::header.yaml was unexpectedly modified in ${OUT_DIR}"
      exit 1
    fi
  elif [[ -e "$HEADER" || -L "$HEADER" ]]; then
    echo "::error::header.yaml was unexpectedly created in ${OUT_DIR}"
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
