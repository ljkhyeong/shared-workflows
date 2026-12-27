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
# 신규 패키지는 병렬 매니페스트 게시 중 일부만 저장된 뒤 거절될 수 있다.
# 로그인·토큰 범위 오류는 재시도하지 않고 동일한 로컬 이미지와 태그를 한 번만 재전송한다.
target="$image:$GITHUB_SHA"
log="$DOCKER_CONFIG/push.log"
docker push "$target" 2>&1 | tee "$log" || {
  result=$?
  if ! grep -Fxq 'error from registry: denied' "$log" || ! grep -Eq ': (Pushed|Mounted from .+|Layer already exists)$' "$log"; then
    exit "$result"
  fi
  echo '::warning::GHCR 레이어 전송 후 게시 거절. 20초 후 같은 태그로 한 번 더 시도합니다.'
  sleep 20
  docker push "$target"
}
digest=$(docker image inspect "$image:$GITHUB_SHA" | jq -er --arg prefix "$image@" '
  [.[0].RepoDigests[] | select(startswith($prefix)) | ltrimstr($prefix)] |
  if length == 1 then .[0] else error("게시한 이미지 digest를 특정할 수 없습니다.") end')
[[ $digest =~ ^sha256:[a-f0-9]{64}$ ]] || fail '게시한 이미지 digest 형식이 올바르지 않습니다.'
echo "digest=$digest" >> "$GITHUB_OUTPUT"
echo "$image@$digest" >> "$GITHUB_STEP_SUMMARY"
