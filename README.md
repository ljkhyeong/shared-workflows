# 공통 GitHub Actions

서비스 저장소에서 호출할 빌드와 검증 절차를 관리한다. 현재는 이전 준비 단계다.

## 빌드 환경

checkout 후 각 복합 액션을 검증된 전체 커밋 SHA로 호출한다. 의존성 설치와 테스트는 호출 저장소에서 실행한다.

- [setup-jvm](actions/setup-jvm/action.yml)에 java-version과 gradle-mode를 지정한다. default는 Gradle 기본 캐시를 사용하고 uncached는 캐시를 끈다. 두 모드 모두 Wrapper를 검증한다. skip은 JAR 실행이나 별도 의존성 제출 작업처럼 JDK만 필요한 경우에 쓴다.
- [setup-node](actions/setup-node/action.yml)에 node-version 또는 node-version-file 중 하나를 지정한다. lockfile에 저장소 기준 package-lock.json 경로를 지정한 경우에만 npm 캐시를 사용한다.

## 첫 적용 기준

- 이미지 빌드와 스캔은 같은 산출물을 사용한다. 전체 CI가 성공하면 검사한 이미지를 재빌드 없이 GHCR에 발행하고 digest를 반환한다.
- 서비스 저장소에서 테스트 명령, 빌드 대상, 배포 조건과 필수 검사 목록을 관리한다. 호출하는 워크플로는 커밋 SHA로 고정한다.
- PR 검사에는 게시 권한을 주지 않는다. 이미지 발행과 GitOps 변경 요청의 권한을 분리한다.
- 공개 저장소에 운영 주소, 비밀값, 사설 배포 설정을 올리지 않는다.

첫 이전에서는 기존 CI와 동일한 소스에서 빌드 대상, 실패 시 차단 여부, 검증 이미지와 발행 이미지의 일치 여부를 비교한다.

## 저장소 설정 검증

[validate.yml](.github/workflows/validate.yml)은 PR과 main 푸시에서 동작한다. 다른 저장소에서는 workflow_call로 호출한다. 별도 입력이나 시크릿은 필요 없다. 호출한 저장소의 YAML과 JSON 문법을 확인하고 actionlint로 워크플로를 검사한다. Kubernetes 스키마와 실제 배포 상태는 별도 검증 대상이다.

## 컨테이너 이미지

각 액션은 `actions/<이름>` 경로와 검증한 전체 커밋 SHA로 호출한다. Linux 실행기에 Docker와 jq가 필요하다.

| 액션 | 입력 | 결과 |
| --- | --- | --- |
| bake | files, 선택 사항인 cache-settings | 현재 실행기에 Bake 이미지를 적재 |
| scan | image, report | 로컬 이미지를 검사하고 JSON 저장. HIGH·CRITICAL, 비밀값 또는 OS 지원 종료 시 실패 |
| publish-ghcr | image, token | 소유자 계정의 GHCR에 커밋 SHA 태그로 발행하고 digest 출력 |

호출자는 Bake 대상과 캐시, 테스트, 보고서 보관을 관리한다. 빌드와 검사에는 패키지 쓰기 권한을 주지 않는다. 여러 이미지를 검사할 때 실패 결과를 모은 경우 반드시 전체 성공을 확인한 뒤 저장한다.

발행 작업은 main 푸시 또는 수동 실행에서만 사용한다. 모든 필수 검사 통과 이후 같은 실행의 검증 이미지를 복원하고 최신 커밋인지 확인한다. 로컬 태그는 `<image>:production`이며 OCI source는 호출 저장소 URL, revision은 커밋 SHA와 일치해야 한다. 발행 단계에만 packages 쓰기 권한이 있는 토큰을 전달한다. 실제 게시 없이 `bash tests/publish.sh`로 거부 조건과 digest 반환을 확인할 수 있다.

레이어 전송 기록 뒤 GHCR이 구체적인 사유 없이 `error from registry: denied`를 반환할 때만 같은 태그로 20초 뒤 한 번 재시도한다. 재빌드하거나 권한을 바꾸지 않는다. 두 번째 실패 시 게시 작업은 실패하고 digest를 출력하지 않는다.

### 버전 PR 병합

`actions/merge-version`은 최신 main을 체크아웃한 작업에서 호출한다. 호출자가 신뢰하는 릴리스로 기존 버전 파일 하나를 생성하고 file, branch, workflow를 지정한다. contents, pull-requests, actions 쓰기 권한과 검사 대기를 포함한 제한 시간이 필요하다. 브랜치 검사 워크플로는 읽기 전용으로 실행하며 필수 검사 실패를 무시하지 않는다.

봇 PR의 기준 커밋, 대상 커밋과 검사 실행을 대조한 뒤 squash 병합한다. publish가 true이면 병합 후 같은 워크플로를 main에서 실행한다. 병합 후 호출만 실패하면 main에서 해당 워크플로를 직접 실행한다.

## GitOps 이벤트 전달

`actions/dispatch-gitops`는 원본 저장소 main의 성공한 게시 작업을 workflow_run으로 받아 호출한다. 호출자는 저장소, 브랜치, 워크플로 경로와 원본 이벤트를 제한하고 소스 체크아웃 없이 보호된 환경에서 client-id, private-key, workflow, release를 전달한다.

앱은 같은 소유자의 gitops에만 설치하고 Actions 쓰기 권한을 준다. 이 권한은 다른 워크플로 실행과 관리에도 사용할 수 있다. 작업이 끝나면 토큰을 폐기한다. 수신자는 release를 최신 실행과 대조하고 GitOps 자체 권한으로만 변경한다. 일시적인 HTTP 오류와 연결 거절, 시간 초과는 최대 두 번 재시도한다. 응답 번호는 요청 접수를 뜻하며 최종 병합은 수신 실행에서 확인한다.
