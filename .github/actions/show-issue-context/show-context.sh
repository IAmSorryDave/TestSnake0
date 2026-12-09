#!/usr/bin/env bash

set -euo pipefail

MAX_BODY_CHARS=2000

main() {
  local body=${ISSUE_BODY:-}
  local labels=${ISSUE_LABELS:-(none)}

  if (( ${#body} > MAX_BODY_CHARS )); then
    body="${body:0:MAX_BODY_CHARS}"$'\n'"…"
  fi
  [[ -n $body ]] || body='(no description)'

  echo "Issue #$ISSUE_NUMBER: $ISSUE_TITLE"
  echo "Author: ${ISSUE_AUTHOR:-unknown}"
  echo "Labels: $labels"

  if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
    {
      printf '## Issue #%s: %s\n\n' "$ISSUE_NUMBER" "$ISSUE_TITLE"
      printf '**Author:** %s\n\n' "${ISSUE_AUTHOR:-unknown}"
      printf '**Labels:** %s\n\n' "$labels"
      printf '```\`markdown\n%s\n````\n' "$body"
    } >> "$GITHUB_STEP_SUMMARY"
  fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
