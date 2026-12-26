#!/usr/bin/env bash
set -euo pipefail

fail() { echo "::error::$1" >&2; exit 1; }
[[ $GITHUB_REF == refs/heads/main && ( $GITHUB_EVENT_NAME == push || $GITHUB_EVENT_NAME == workflow_dispatch ) ]] ||
  fail 'main 푸시 또는 수동 실행에서만 게시합니다.'
[[ $GITHUB_SHA =~ ^[0-9a-f]{40}$ && $IMAGE_NAME =~ ^[a-z0-9]+([._-][a-z0-9]+)*$ ]] ||
  fail '커밋 또는 패키지 이름이 올바르지 않습니다.'
token=${GHCR_TOKEN:?패키지 쓰기 토큰이 필요합니다.}
unset GHCR_TOKEN

local_image="$IMAGE_NAME:production"
owner=$(printf '%s' "$GITHUB_REPOSITORY_OWNER" | tr '[:upper:]' '[:lower:]')
image="ghcr.io/$owner/$IMAGE_NAME"
docker image inspect "$local_image" | jq -e --arg sha "$GITHUB_SHA" --arg source "$GITHUB_SERVER_URL/$GITHUB_REPOSITORY" '
  .[0].Config.Labels | .["org.opencontainers.image.revision"] == $sha and
  .["org.opencontainers.image.source"] == $source' >/dev/null || fail '이미지 출처 또는 커밋이 다릅니다.'

umask 077
DOCKER_CONFIG=$(mktemp -d)
export DOCKER_CONFIG
trap 'rm -rf "$DOCKER_CONFIG"' EXIT
printf '%s' "$token" | docker login ghcr.io --username "$GITHUB_ACTOR" --password-stdin
unset token
docker tag "$local_image" "$image:$GITHUB_SHA"
docker push "$image:$GITHUB_SHA"
digest=$(docker image inspect "$image:$GITHUB_SHA" | jq -er --arg prefix "$image@" '
  [.[0].RepoDigests[] | select(startswith($prefix)) | ltrimstr($prefix)] |
  if length == 1 then .[0] else error("게시한 이미지 digest를 특정할 수 없습니다.") end')
[[ $digest =~ ^sha256:[a-f0-9]{64}$ ]] || fail '게시한 이미지 digest 형식이 올바르지 않습니다.'
echo "digest=$digest" >> "$GITHUB_OUTPUT"
echo "$image@$digest" >> "$GITHUB_STEP_SUMMARY"
