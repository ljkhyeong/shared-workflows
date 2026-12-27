#!/usr/bin/env bash
set -euo pipefail
[[ "$GITHUB_REF" == refs/heads/main && "$GITHUB_EVENT_NAME" == workflow_run ]]
[[ "$WORKFLOW" =~ ^[a-z0-9-]+\.yml$ && "$RELEASE" =~ ^[1-9][0-9]*$ ]]
# 타임아웃 뒤 같은 요청이 도착해도 수신 측에서 실행 번호로 중복을 제거한다.
body=$(jq -nc --arg id "$RELEASE" '{ref:"main",inputs:{release:$id}}')
curl --silent --show-error --fail --connect-timeout 5 --max-time 20 \
  --retry 2 --retry-connrefused --retry-max-time 75 \
  -H "Authorization: Bearer ${GH_TOKEN:?}" -H 'X-GitHub-Api-Version: 2026-03-10' \
  -H 'Content-Type: application/json' --data "$body" \
  "$GITHUB_API_URL/repos/$GITHUB_REPOSITORY_OWNER/gitops/actions/workflows/$WORKFLOW/dispatches" |
  jq -er '.workflow_run_id | numbers | "릴리스 \(env.RELEASE) 전달 완료, GitOps 실행 \(.)"'
