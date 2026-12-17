# AI 비서 통합 대시보드

한국어 · [English](README.en.md)

Mac에서 기존 Claude Code 작업을 살펴보고, Codex에 일을 맡기고, 구독 한도와 답변을 확인합니다.

**첫 개발 빌드** · [실제 실행과 검증 기록](docs/demo-validation.md) · [MVP 계획](docs/mvp-plan.md)

## 실행

macOS 14 이상과 Swift 5.9 이상의 Apple 개발 도구가 필요합니다. Apple Silicon에서 Swift 6.4.4로 확인했습니다. 저장소 루트에서 실행합니다.

```sh
Scripts/native.sh check --legacy-driver
Scripts/native.sh build --legacy-driver
open ".codex/work/AI Assistant Dashboard.app"
```

확인한 Mac에서는 기본 Swift 드라이버가 종료돼 호환 옵션을 썼습니다. 일반적인 환경에서는 `--legacy-driver`를 생략합니다. 로컬 임시 서명 빌드입니다. 앱을 빌드 위치에 두세요. 외장 디스크를 쓰는 경우 macOS의 이동식 볼륨 접근 허용이 필요합니다.

**둘러보기**로 예시 작업을 검색하고 테마를 바꿔 볼 수 있습니다. 실제 계정 연결은 필요 없습니다.

## 첫 작업

1. **폴더 선택**으로 Claude Code 작업을 관찰할 프로젝트를 연결합니다. **예시 프로젝트**는 저장소의 `Examples` 폴더를 엽니다.
2. **새 작업**에서 Codex를 고릅니다. 예시 프로젝트에서는 **예시 회의록**을 누르면 요청과 문서가 채워집니다. 직접 첨부할 때는 선택한 프로젝트 안의 UTF-8 텍스트나 마크다운 파일을 씁니다. 최대 64KB입니다.
3. **미리보기**에서 보낼 내용을 확인합니다. **실행 조건 확인**은 데스크톱 앱의 Codex 세션 한 개를 엽니다. 설정을 확인한 뒤 **맡기기**를 누르면 실제 요청을 보냅니다. 연결한 구독이 사용됩니다.
4. 목록에서 답변을 읽고 복사합니다. **사용량**에서는 구독 한도와 확인 시각을 봅니다. `⌘N`으로 작성하고 `⌘F`로 검색하며 `⌘R`로 새로고침합니다.

| 비서 | 이 빌드에서 가능한 일 |
|---|---|
| Claude Code | 연결한 폴더의 세션과 마지막 응답 사용량 확인, 재개 명령 복사 |
| Codex | ChatGPT 로그인과 데스크톱에 포함된 실행 도구로 요청 제출, 결과 복원, 한도 확인. 승인·중지는 실제 검증 중 |
| Gemini | Antigravity의 `agy usage --json`으로 공유 한도 확인. 작업 제출은 추후 지원 |
| Meta Muse · Claude Duet · ChatGPT Dots | 요청 복사, 사용자의 전달 확인, 결과 붙여넣기. 자동 전송 없음 |

앱 기록은 `.codex/work/DashboardData/`의 로컬 SQLite에 보관합니다. 외부 세션 본문은 저장하지 않습니다. 관찰한 메타데이터는 30일간 유지하며 **연결 관리**에서 관찰을 끄거나 외부 기록을 지울 수 있습니다. 앱에 직접 맡긴 요청과 결과는 개별 삭제할 수 있습니다. 개인 자료가 포함될 수 있으니 DB와 `.codex/`를 공유하지 마세요.

다른 에이전트가 호출하는 전용 스킬, 자동 배분, 주간 예약은 후속 단계입니다. 실제 앱에서 외장 디스크 권한을 받은 뒤 첫 작업 전체를 검증할 때까지 저장소는 비공개로 유지합니다.

## 문서

- [PRD v0.6과 인수 기준 13개](docs/requirements.md)
- [MVP 개발 순서와 예상 일정](docs/mvp-plan.md)
- [개발 단계별로 결정할 사항과 추천안](docs/mvp-decisions.md)
- [OFFICESTRA·Codealong에서 재사용할 코드와 직접 개발할 기능](docs/source-reuse.md)
- [유사 제품 18개의 지원 범위와 가격 비교](docs/market-landscape.md)
- [Orca, Oh My OpenAgent, Conductor, CodexBar 구현 비교](docs/research.md)
- [설계 제안 0001 · 같은 실행을 두 번 세지 않는 방법](docs/decisions/0001-execution-tracking.md)
- [기여와 변경 기록 작성 방법](CONTRIBUTING.md)

## 라이선스

이 프로젝트는 [Apache License 2.0](LICENSE)을 적용합니다. 앱은 개인에게 무료로 제공할 계획입니다. 연결하는 AI 서비스의 이용료와 구독 한도는 각 서비스가 정합니다.
