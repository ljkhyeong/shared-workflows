#!/usr/bin/env bash
set -euo pipefail
[[ "$GITHUB_REF" == refs/heads/main && "$GITHUB_EVENT_NAME" =~ ^(push|schedule|workflow_dispatch)$ ]]
[[ "$BRANCH" =~ ^automation/[a-z-]+-[0-9]+$ && "$WORKFLOW" =~ ^[a-z-]+\.yml$ ]]
repo="repos/$GITHUB_REPOSITORY"
dispatch() {
  gh api -H 'X-GitHub-Api-Version: 2026-03-10' "$repo/actions/workflows/$WORKFLOW/dispatches" \
    -f ref="$1" | jq -er '.workflow_run_id | numbers'
}
check_pr() {
  gh api "$repo/pulls/$number" | jq -e --arg repo "$GITHUB_REPOSITORY" --arg branch "$BRANCH" \
    --arg base "$GITHUB_SHA" --arg head "$head" '
    .state=="open" and .draft==false and .user.login=="github-actions[bot]"
    and .head.repo.full_name==$repo and .head.ref==$branch and .head.sha==$head
    and .base.ref=="main" and .base.sha==$base and .commits==1 and .changed_files==1' >/dev/null
}

test "$(git rev-parse HEAD)" = "$GITHUB_SHA"
git add -- "$FILE"
if git diff --cached --quiet; then exit 0; fi
test "$(git diff --cached --name-only)" = "$FILE"
test "$(git diff --cached --diff-filter=M --name-only)" = "$FILE"
test "$(gh api "$repo/commits/main" --jq .sha)" = "$GITHUB_SHA"
pr=$(gh pr list --base main --head "$BRANCH" --state all --json state,number)
state=$(jq -r '.[0].state // empty' <<<"$pr")
if [[ -n "$state" && "$state" != OPEN ]]; then exit 0; fi

title="ci: $FILE 버전 갱신"
if git ls-remote --exit-code origin "refs/heads/$BRANCH"; then
  git fetch origin "refs/heads/$BRANCH"
  head=$(git rev-parse FETCH_HEAD)
  test "$(git rev-parse 'FETCH_HEAD^{tree}')" = "$(git write-tree)"
  test "$(git rev-parse FETCH_HEAD^)" = "$GITHUB_SHA"
else
  test -z "$state"
  git config user.name 'github-actions[bot]'
  git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
  git commit -m "$title"
  head=$(git rev-parse HEAD)
  git push origin "HEAD:refs/heads/$BRANCH"
fi
if [[ -z "$state" ]]; then
  url=$(gh pr create --base main --head "$BRANCH" --title "$title" \
    --body "검증 성공 시 같은 커밋만 자동 병합합니다. $GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID")
  number=${url##*/}
else
  number=$(jq -er '.[0].number' <<<"$pr")
fi
[[ "$number" =~ ^[0-9]+$ ]]
check_pr
id=$(dispatch "$BRANCH")
echo "$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$id"
while true; do
  run=$(gh api "$repo/actions/runs/$id")
  jq -e --arg head "$head" --arg branch "$BRANCH" --arg path ".github/workflows/$WORKFLOW" \
    '.head_sha==$head and .head_branch==$branch and .path==$path and .event=="workflow_dispatch"' <<<"$run" >/dev/null
  if [[ $(jq -r .status <<<"$run") == completed ]]; then
    jq -e '.conclusion=="success"' <<<"$run" >/dev/null
    break
  fi
  sleep 15
done
check_pr
merged=$(gh api -X PUT "$repo/pulls/$number/merge" -f sha="$head" -f merge_method=squash |
  jq -er 'select(.merged==true) | .sha')
if [[ "$PUBLISH" == true ]]; then
  test "$(gh api "$repo/commits/main" --jq .sha)" = "$merged"
  dispatch main
fi
