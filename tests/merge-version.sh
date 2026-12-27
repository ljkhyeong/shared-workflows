#!/usr/bin/env bash
set -euo pipefail
script="$PWD/actions/merge-version/merge.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q --bare remote.git
git init -q -b main work
cd work
git remote add origin "$tmp/remote.git"
export FILE=version BRANCH=automation/test-1 WORKFLOW=test.yml PUBLISH=true
export GITHUB_REF=refs/heads/main GITHUB_EVENT_NAME=push GITHUB_REPOSITORY=test/example
export GITHUB_RUN_ID=1 GITHUB_SERVER_URL=https://example.org
echo old > version
echo original > other
git add .
git -c user.name=test -c user.email=test@example.org commit -qm base
GITHUB_SHA=$(git rev-parse HEAD)
export GITHUB_SHA
cat > "$tmp/gh" <<'MOCK'
#!/usr/bin/env bash
set -eu
case "$*" in
  'pr list'*) echo '[]' ;;
  'pr create'*) echo https://example.org/pull/1 ;;
  *commits/main*) if test -f ../merged; then echo merged; else echo "$GITHUB_SHA"; fi ;;
  *dispatches*) echo "$*" >> ../dispatch; echo '{"workflow_run_id":7}' ;;
  *actions/runs/7)
    touch ../checked
    jq -n --arg sha "$(git rev-parse HEAD)" --arg result "$RESULT" \
      '{head_sha:$sha,head_branch:env.BRANCH,path:".github/workflows/test.yml",event:"workflow_dispatch",status:"completed",conclusion:$result}' ;;
  *pulls/1/merge*)
    [[ "$*" == *"sha=$(git rev-parse HEAD)"* ]]
    touch ../merged
    echo '{"merged":true,"sha":"merged"}' ;;
  *pulls/1)
    sha=$(git rev-parse HEAD)
    if [[ "$CASE" == changed && -f ../checked ]]; then sha=changed; fi
    jq -n --arg sha "$sha" '{state:"open",draft:false,user:{login:env.AUTHOR},commits:1,changed_files:1,
      head:{repo:{full_name:env.GITHUB_REPOSITORY},ref:env.BRANCH,sha:$sha},base:{ref:"main",sha:env.GITHUB_SHA}}' ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$tmp/gh"
export PATH="$tmp:$PATH"
for CASE in extra human failed changed success; do
  export CASE AUTHOR='github-actions[bot]' RESULT=success
  export BRANCH="automation/$CASE-1"
  rm -f ../checked ../dispatch
  git switch -q --detach -f "$GITHUB_SHA"
  echo new > version
  case "$CASE" in
    extra) echo unexpected > other; git add other ;;
    human) AUTHOR=person ;;
    failed) RESULT=failure ;;
  esac
  if bash "$script"; then
    test "$CASE" = success
    test -f ../merged
    grep -q 'ref=main' ../dispatch
  else
    test "$CASE" != success
    test ! -f ../merged
  fi
done
