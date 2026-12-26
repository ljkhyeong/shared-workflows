#!/usr/bin/env bash
set -euo pipefail

# 네트워크와 실제 토큰 없이 Docker 호출 경계에서 게시 조건을 확인한다.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export PATH="$work:$PATH" GITHUB_OUTPUT="$work/output" GITHUB_STEP_SUMMARY="$work/summary"
export GITHUB_REPOSITORY=Example/sample GITHUB_REPOSITORY_OWNER=Example GITHUB_SERVER_URL=https://github.com
export GITHUB_REF=refs/heads/main GITHUB_EVENT_NAME=push GITHUB_ACTOR=test GHCR_TOKEN=fixture
export IMAGE_NAME=sample GITHUB_SHA=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
export digest="sha256:$(printf 'b%.0s' {1..64})"
cat > "$work/docker" <<'DOCKER'
#!/usr/bin/env bash
set -eu
case "$1" in
  image)
    if [[ $3 == sample:production ]]; then
      jq -n --arg sha "${revision:-$GITHUB_SHA}" '[{Config:{Labels:{"org.opencontainers.image.source":"https://github.com/Example/sample","org.opencontainers.image.revision":$sha}}}]'
    else
      jq -n --arg digest "$digest" '[{RepoDigests:["ghcr.io/other/sample@old",("ghcr.io/example/sample@"+$digest)]}]'
    fi ;;
  login) grep -qx fixture && echo login >> "$GITHUB_STEP_SUMMARY" ;;
  tag) test "$2" = sample:production ;;
  push) test "$2" = "ghcr.io/example/sample:$GITHUB_SHA" ;;
  *) exit 1 ;;
esac
DOCKER
chmod +x "$work/docker"
publish=actions/publish-ghcr/publish.sh
for invalid in GITHUB_REF=refs/heads/dev GITHUB_EVENT_NAME=pull_request_target revision=old IMAGE_NAME=other/sample; do
  if env "$invalid" bash "$publish" 2>/dev/null; then exit 1; fi
  test ! -e "$GITHUB_STEP_SUMMARY"
done
if digest=invalid bash "$publish" 2>/dev/null; then exit 1; fi
test ! -e "$GITHUB_OUTPUT"
bash "$publish"
grep -Fx "digest=$digest" "$GITHUB_OUTPUT"
