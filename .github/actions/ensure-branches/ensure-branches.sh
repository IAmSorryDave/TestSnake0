#!/usr/bin/env bash
set -euo pipefail

if [[ $# -eq 0 ]]; then
  echo "usage: $0 <branch> [<branch>...]" >&2
  exit 1
fi

git fetch --no-tags origin '+refs/heads/*:refs/remotes/origin/*'
sha=$(git rev-parse HEAD)
failed=()

for branch in "$@"; do
  if git ls-remote --exit-code --heads origin "refs/heads/$branch" >/dev/null; then
    echo "Branch '$branch' already exists, skipping."
    continue
  fi

  echo "Creating branch '$branch' from ${sha:0:7}."
  pushed=0
  for attempt in 1 2 3; do
    if git push --no-thin origin "$sha:refs/heads/$branch"; then
      pushed=1
      break
    fi
    echo "Attempt $attempt for '$branch' failed; retrying..." >&2
    sleep $((attempt * 5))
  done

  if [[ $pushed -ne 1 ]]; then
    echo "::error::Could not create branch '$branch' after 3 attempts." >&2
    failed+=("$branch")
  fi
done

if [[ ${#failed[@]} -gt 0 ]]; then
  echo "::error::Failed branches: ${failed[*]}" >&2
  exit 1
fi
