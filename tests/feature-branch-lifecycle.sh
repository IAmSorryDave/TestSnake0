#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT
mkdir -p "$TEMP_DIR/bin"

cat >"$TEMP_DIR/bin/gh" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail

printf '%s\n' "$*" >>"$GH_LOG"

case "$*" in
  *"branches?per_page=100"*)
    if [[ "${ISSUE_NUMBER:-}" == "53" ]]; then
      printf '%s\n' \
        "development" \
        "feature/issue-53-calculator-feature"
    else
      printf '%s\n' \
        "development" \
        "feature/issue-53-calculator-feature" \
        "feature/issue-54--parent-53-addition-function-module" \
        "feature/issue-55--parent-54-test-data-module"
    fi
    ;;
  *"issues/54/parent"*)
    echo 53
    ;;
  *"issues/53/parent"*)
    echo "HTTP 404: no parent" >&2
    exit 1
    ;;
  *"issues/54/sub_issues?per_page=100"*)
    echo 55
    ;;
  *"issues/55/sub_issues?per_page=100"*)
    ;;
  *"contents/specification/features/feature/issue-53-calculator-feature/header.yaml"*)
    printf '%s' 'feature:
  status: open
' | base64 -w0
    ;;
  *"issues/55 --jq .state"*)
    echo open
    ;;
esac
MOCK
chmod +x "$TEMP_DIR/bin/gh"

GH_LOG="$TEMP_DIR/gh.log" \
GH_TOKEN=test \
REPO=IAmSorryDave/TestSnake0 \
ISSUE_NUMBER=54 \
ISSUE_ACTION=closed \
PATH="$TEMP_DIR/bin:$PATH" \
  bash "$REPO_ROOT/.github/actions/feature-branch-lifecycle/branch-lifecycle.sh"

grep -Fq 'issues/55 -f state=closed -f state_reason=completed' "$TEMP_DIR/gh.log"
grep -Fq 'git/refs/heads/feature/issue-55--parent-54-test-data-module' "$TEMP_DIR/gh.log"
grep -Fq 'git/refs/heads/feature/issue-54--parent-53-addition-function-module' "$TEMP_DIR/gh.log"

child_merge=$(grep -nF 'base=feature/issue-54--parent-53-addition-function-module -f head=feature/issue-55--parent-54-test-data-module' "$TEMP_DIR/gh.log" | cut -d: -f1)
child_close=$(grep -nF 'issues/55 -f state=closed' "$TEMP_DIR/gh.log" | cut -d: -f1)
child_delete=$(grep -nF 'git/refs/heads/feature/issue-55--parent-54-test-data-module' "$TEMP_DIR/gh.log" | cut -d: -f1)
parent_merge=$(grep -nF 'base=feature/issue-53-calculator-feature -f head=feature/issue-54--parent-53-addition-function-module' "$TEMP_DIR/gh.log" | cut -d: -f1)
parent_delete=$(grep -nF 'git/refs/heads/feature/issue-54--parent-53-addition-function-module' "$TEMP_DIR/gh.log" | cut -d: -f1)

[[ "$child_merge" -lt "$child_close" ]]
[[ "$child_close" -lt "$child_delete" ]]
[[ "$child_delete" -lt "$parent_merge" ]]
[[ "$parent_merge" -lt "$parent_delete" ]]

GH_LOG="$TEMP_DIR/root-issue-gh.log" \
GH_TOKEN=test \
REPO=IAmSorryDave/TestSnake0 \
ISSUE_NUMBER=53 \
ISSUE_ACTION=closed \
PATH="$TEMP_DIR/bin:$PATH" \
  bash "$REPO_ROOT/.github/actions/feature-branch-lifecycle/branch-lifecycle.sh"

grep -Fq 'base=development -f head=feature/issue-53-calculator-feature' "$TEMP_DIR/root-issue-gh.log"
