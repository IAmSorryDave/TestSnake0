#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$SCRIPT_DIR/lib/log.sh"
source "$SCRIPT_DIR/lib/retry.sh"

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
  if retry_command 3 5 git push --no-thin origin "$sha:refs/heads/$branch"; then
    pushed=1
  done

  if [[ $pushed -ne 1 ]]; then
    gha_error "Could not create branch '$branch' after 3 attempts."
    failed+=("$branch")
  fi
done

if [[ ${#failed[@]} -gt 0 ]]; then
  gha_error "Failed branches: ${failed[*]}"
  exit 1
fi
