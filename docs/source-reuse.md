# OFFICESTRA와 Codealong 소스 재사용 검토

2026-12-17 · 기술 선택 제안 · [제품 요구사항](./requirements.md) · [비교한 제품 18개](./market-landscape.md)

**첫 시연은 두 앱을 설치하지 않아도 돌아가도록 만들자.** OFFICESTRA에서 작게 분리된 Swift 코드, Codealong에서 로그 판독과 중복 집계 방식을 가져올 수 있다. 누가 실행을 허용했는지, 기존 작업과 새 요청이 같은지, 어느 시점에 추가 호출을 막아야 하는지는 우리 앱이 직접 관리해야 한다.

기술 선택은 **첫 시연까지 Swift와 SwiftUI로 진행하고, Codealong의 로그 처리 규칙을 Swift로 구현하는 안**을 추천한다. 현재 필요한 증분 읽기 한 가지를 위해 Rust 빌드와 두 언어 사이의 호출 경계를 추가하는 비용이 크다. 여러 CLI의 대량 로그를 함께 처리할 때 병목이 실측되거나 다른 운영체제를 지원하기로 하면 Rust 모듈 도입을 다시 검토한다.

## 무엇을 어느 수준까지 가져올 수 있나

| 기능 | 소스에서 확인한 동작 | 추천 |
|---|---|---|
| 한도 오류 판별 | [OFFICESTRA의 한도 분류기](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/Sources/OfficeCore/AgentUsageLimitClassifier.swift#L3-L53)는 Foundation만 써서 한국어·영어 오류와 일부 오류 코드를 판별한다. | **Swift를 쓴다면 소스 재사용 1순위.** 구조화된 오류가 없을 때 실패 메시지에만 적용한다. 일반 답변에서 찾은 ‘한도 초과’ 문구로 계정을 차단하거나 잔여량을 추정하지 않는다. |
| 질문과 결과 표시 | [선택지 분리](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/Sources/OfficeCore/AgentQuestionPresentation.swift#L15-L52)와 [스트리밍 마크다운 분리](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/Sources/OfficeCore/StreamingMarkdownSplitter.swift#L24-L43)는 외부 UI 라이브러리에 의존하지 않는다. | **필요할 때 파일 단위 재사용.** 직접 받은 결과를 표시하는 데 한정한다. 텍스트에서 추려낸 선택지는 권한 승인의 증거가 될 수 없다. |
| CLI 진행 표시 | [세 CLI의 JSON 이벤트 판독](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/Sources/OfficeCore/AgentProgressEventParser.swift#L5-L27)은 [자체 에이전트 열거형](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/Sources/OfficeCore/CharacterConfiguration.swift#L5-L15)을 받고 한국어 문장을 만든다. | **일부 수정.** 이벤트 판독 규칙만 옮겨 상태와 표시 문구를 분리한다. 명령 인자와 원문을 관찰 기록에 남기지 않는다. |
| 외부 로그의 증분 읽기 | [Codealong의 tailer.rs](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/sys/src/tailer.rs#L1-L128)는 마지막 줄이 덜 쓰였으면 기다리고, 지나치게 긴 줄은 메모리를 제한하며 처리한다. 파일이 읽은 위치보다 짧아지면 처음부터 읽는다. | **Rust를 채택하면 모듈 재사용 후보.** 실행부는 표준 라이브러리와 memchr에 의존한다. Swift 단독이면 동작 규칙을 이식하고, 같은 경로에 파일이 교체된 경우까지 확인한다. 건너뛴 기록은 누락으로 표시한다. |
| 중복 없는 사용량 집계 | [Codealong의 저장 트랜잭션](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/ledger.rs#L779-L824)은 사용량과 마지막 읽은 위치를 함께 저장한다. [호출 갱신](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/ledger.rs#L902-L929)은 같은 호출이 반복 기록되면 항목별 최대값을 보존한다. | **저장 규칙을 응용.** 누적되는 동일 호출에만 최대값을 적용한다. 상위·하위 보고의 포함 관계와 서로 다른 시점의 정정값은 별도로 판단한다. |
| 위임 후 연결 복구 | [OFFICESTRA 전달 테이블](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/database/migrations/054_persistent_reply_routes.sql#L13-L16)은 원 답변과 수신자 조합을 고유하게 만든다. [전송 복구](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/backend-rs/src/reply_delivery.rs#L401-L418)는 접수 불명인 건을 따로 남긴다. | **상태와 중복 방지 원칙을 채택.** PostgreSQL 테이블과 직원 모델은 분리한다. 같은 담당에게 다른 단계를 맡길 수 있게 단계와 실행 시도도 구분한다. |
| 반복 예약 | [Codealong의 시간 계산](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/schedules/rule.rs#L569-L603)과 [예약 실행 판단](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/schedules/runner.rs#L495-L526)은 분리돼 있다. 설정에 따라 놓친 예약을 일주일 이내에 한 번 실행할 수 있다. | **시간 계산은 참고하고 실행 정책은 직접 구현.** 앱 재시작을 실행 허가로 취급하지 않는다. 한도나 승인 조건을 확인하지 못한 무인 회차는 건너뛰고 알리는 안을 유지한다. |

‘소스 재사용’은 의존성과 인터페이스를 정적으로 검토한 후보를 뜻한다. 현재 프로젝트에는 두 제품의 코드가 들어 있지 않다.

## 직접 개발해야 할 부분

### 1. 기존 작업을 보여 주고, 명시적으로 맡긴 작업만 실행하기

[Codealong의 Reader](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/harness.rs#L1456-L1476)는 처음 목록을 읽는 일과 변경분을 반영하는 일을 나눈다. [Claude 세션 탐색](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/claude/reader.rs#L158-L205)과 [Codex 세션 탐색](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/codex/mod.rs#L1433-L1484)은 각 도구가 남긴 자료를 사용한다. 앱에서는 사용자가 연결한 프로젝트로 범위를 제한하고 상태, 실행 식별자, 시각, 모델, 사용량만 기본 기록으로 남긴다.

[Codealong의 출처 기록](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/origins.rs#L1-L9)은 자체 시작 명령이나 실행 중 관찰한 관계를 보완한다. 외부에서 Claude가 Codex를 불렀더라도 연결 근거가 사라졌다면 독립 작업으로 둔다. 같은 폴더와 시각만으로 묶지 않는다. 새 스킬이 보낸 작업은 전송 전에 식별자를 저장하고, 응답이 오면 서비스가 발급한 세션과 실행 번호를 연결한다.

[Codealong의 명령줄 인터페이스](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/cli.rs#L1-L11)와 [하위 작업 알림](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/helpers.rs#L1-L8)을 참고한다. 우리 스킬에는 담당 조회, 맡기기, 변경분 확인, 결과 읽기, 중단을 제공한다. 긴 답변을 상위 대화에 반복해서 주입하지 않고 작업 번호와 상태를 먼저 반환한다. 결과 전달만 실패했다면 저장된 결과를 다시 전달한다. 기존 요청을 다시 실행하지 않는다.

### 2. 각 앱의 설정과 권한을 보존하는 실행 경로

[OFFICESTRA의 Codex 연결](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/backend-rs/src/agent_runtime/codex_app_server.rs#L148-L171)에서 새 대화와 재개, 실행의 구분은 참고할 만하다. 다만 승인 정책을 지정하고 [실행 인자 구성](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/backend-rs/src/agent_runtime/launch.rs#L117-L225)에서 모델·추론 강도·권한 등을 덮어쓸 수 있다. 우리 앱은 원래 앱의 설정을 상속하는지 먼저 확인하고, 핵심 설정을 검증하지 못한 단계는 보류한다. [자동 전달 안내를 요청문에 덧붙이는 방식](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/backend-rs/src/reply_delivery.rs#L45-L55)도 채택하지 않는다. 대시보드의 관리 정보는 모델 입력과 분리한다.

| 경로 | 가져올 동작 | 직접 구현할 경계 |
|---|---|---|
| Codex | [계정 한도 조회](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/backend-rs/src/usage_summary.rs#L520-L528)와 [시간순으로 최신 보고 선택](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/codex/usage.rs#L24-L41) | [공식 app-server](https://developers.openai.com/codex/app-server/)의 `account/rateLimits/read`와 변경 알림을 사용한다. [고정된 두 기간만 읽는 방식](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/backend-rs/src/usage_summary.rs#L227-L255)을 확장해 `rateLimitsByLimitId`를 확인한다. 같은 한도의 기본 표시와 상세 보고는 합산하지 않는다. [초기화 시각이 지나면 사용률을 0으로 표시하는 로직](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/codex/usage.rs#L70-L75)은 새로 확인한 값과 구별한다. |
| Claude Code | [모델 호출의 입력·출력·캐시 구분](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/claude/transcript.rs#L1901-L1941) | [Codealong의 별도 인증정보 조회](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/claude/usage.rs#L1-L6)와 [OFFICESTRA의 인증정보 처리](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/backend-rs/src/usage_summary.rs#L947-L974)를 복제하지 않는다. [공식 `/usage` 보고서](https://code.claude.com/docs/en/agent-sdk/typescript#sdkusagereport)의 `rate_limits.limits`를 읽는다. 이 형식은 실험 단계다. 지원하지 않는 버전·계정은 미확인으로 표시하고 기존 [상태 표시줄](https://code.claude.com/docs/en/statusline)은 그대로 둔다. |
| Gemini | [Antigravity의 모델 그룹별 잔여 비율 해석](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/antigravity/usage.rs#L199-L224) | [공식 명령](https://antigravity.google/docs/cli/commands/usage/)인 `agy usage --json`을 지원하는 버전과 로그인 방식에서만 조회한다. [기존 출력 모드](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/antigravity/usage.rs#L136-L153)를 무조건 추론 비용이 발생하는 요청으로 분류할 근거는 없다. 조회가 실패하면 이전 값과 확인 시각을 남긴다. Gemini CLI나 직접 API로 전환하지 않는다. |

### 3. 재시도와 중복 보고를 구분해 사용량 집계하기

Codealong의 식별 규칙은 제공자마다 다르다. [Claude](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/claude/transcript.rs#L1912-L1927)는 메시지 ID와 있으면 요청 ID를 조합한다. [Codex](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/codex/rollout.rs#L370-L399)는 같은 누적값의 반복을 걸러내고 직전 호출 사용량을 읽는다. [Antigravity](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/antigravity/transcript.rs#L56-L93)는 대화와 단계 번호를 조합한다. 이 키들은 해당 자료의 범위에서 사용하고, 서로 다른 서비스의 동일 실행을 판정하는 공통 키로 간주하지 않는다.

[OFFICESTRA의 누적값 차감](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/backend-rs/src/agent_runtime/usage.rs#L43-L64)은 수치가 역행하면 차이를 구하지 않는다. 다만 [호출하는 함수](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/backend-rs/src/agent_runtime/usage.rs#L93-L99)는 차감에 실패할 때 현재 사용량 전체를 반환할 수 있다. 우리 앱에서는 기준점이나 집계 범위가 불명확하면 확정 합계에서 분리한다.

| [기존 설계의 사례](./decisions/0001-execution-tracking.md) | 우리가 표시할 값 |
|---|---|
| 상위 자체 2,000과 하위 자체 3,000. 하위 완료가 두 곳에서 보고됨 | 하위 실행을 한 번 세어 5,000토큰 |
| 하위 3,000이 이미 포함된 상위 누적 합계 5,000 | 5,000토큰으로 표시하고 하위 3,000은 세부 정보로 제공 |
| 상위와 하위의 포함 관계나 기준 시각이 불명확함 | 개별 수치와 사유를 표시하고 합계 확정 보류 |

앞의 두 사례는 결과가 같아도 해결 방식이 다르다. 첫 사례에는 중복 보고 판별이, 두 번째에는 상위 수치의 포함 범위가 필요하다. 실제로 승인받아 다시 실행한 시도는 각각 별도 소비로 기록한다.

### 4. 협업 횟수와 비용을 사용자가 정하기

- [Codealong의 계정 선택](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/start/auto.rs#L352-L398)은 사용량과 한도 기준을 비교한다. [입력에 맞는 기존 작업을 고르는 추천](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/route.rs#L782-L802)에는 설정에 따라 [판단용 모델](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/decisions.rs#L1-L17)이 쓰일 수 있다. 사용 가능한 구독을 고르는 일과 업무에 적합한 비서를 고르는 일은 분리한다.
- [Codealong의 감시 기능](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/schedules/orchestrate.rs#L1-L17)은 관련 변화가 있을 때만 조율 역할을 맡은 에이전트를 깨운다. 우리 앱은 관찰·추천·한도 조회에서 별도 모델 호출을 하지 않는 것을 목표로 삼는다. 사용자가 요청한 협업과 대시보드가 추가한 호출은 구분해 표시한다.
- 프로젝트별 선호, 사용 가능한 도구, 자료를 보낼 수 있는 범위와 한도로 먼저 후보를 좁힌다. 사용자가 직접 지정한 모델은 고정한다. 여러 비서에 넘기는 작업은 허용한 단계와 횟수 안에서만 실행하고 순환 전달을 막는다. 한도 소진을 이유로 다른 계정이나 유료 API에 임의로 넘기지 않는다.

### 5. Muse·Duet·Dots를 별도 비서로 연결하기

검토한 두 앱의 코딩 에이전트 연결만으로 개인 비서 세 종의 제어까지 확보되지 않는다. 각 제품의 공식 연결 경로에서 제출, 접수 확인, 진행, 결과 회수, 현재 작업 취소, 반복 일정 등록과 중지를 따로 검증한다. 지원이 확인되지 않으면 요청문을 준비하고 ‘직접 전달 필요’로 표시한다. 사용자가 전달을 확인했어도 결과를 받기 전에는 완료로 세지 않는다. [Crosswalk 비교](./market-landscape.md)는 별도 연결 대안에 대한 조사다.

## 첫 시연에 적용할 순서

1. **Claude Code 작업 한 건을 관찰한다.** 허용한 폴더에서 기존 작업을 찾아 출처를 표시한다. 연결이 없거나 상태를 판별하지 못했다면 각각 구분한다. 관찰만으로 모델 요청이 생성되지 않는지 확인한다.
2. **앱에서 Codex에 한 건을 맡긴다.** 기존 설정 확인, 전송 전 기록, 실제 접수 확인, 결과 회수와 재시작 복원까지 검증한다. 접수 불명일 때 같은 일을 자동으로 다시 보내지 않는다.
3. **같은 과정을 전용 스킬로 실행한다.** 앱과 스킬이 같은 기록과 권한 검사를 사용한다. CLI 관찰에도 잡힌 실행을 두 번 세지 않도록 앞의 계산 사례와 대조한다. Antigravity는 모델 그룹 한도와 실제 Gemini 실행을 별개로 확인한다.

이 순서는 제안이다. 첫 실행 대상은 기존 데스크톱 설정과 결과 회수 검증을 통과한 뒤 정한다. 양방향 위임, 개인 비서 자동 전달, 무인 예약은 각 경로가 확인된 만큼 확장한다.

## 라이선스와 출처 관리

| 대상 | 코드 도입 시 필요한 조치 |
|---|---|
| [OFFICESTRA의 MIT 원문](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/LICENSE) | 복사한 파일 또는 실질적 부분을 배포할 때 원 저작권 고지와 허가문을 포함한다. 프로젝트의 Apache-2.0 파일과 함께 원문을 보존한다. |
| [Codealong의 Apache-2.0](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/LICENSE) | 배포 시 라이선스를 제공하고 관련 고지를 유지한다. 수정한 파일에는 변경 사실을 명시하고 [NOTICE](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/NOTICE) 중 적용되는 내용을 함께 제공한다. 제품 이름과 로고를 사용할 권리는 별개다. |
| 외부 의존성 | [Codealong의 제3자 고지](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/THIRD_PARTY_NOTICES.md#L1-L12)와 실제로 포함할 의존성의 라이선스를 확인한다. OFFICESTRA의 외부 터미널 패키지, 그림, 폰트도 별도로 검토한다. |

실제 도입 커밋에는 원본 저장소·커밋·파일 경로, 수정 내용, 적용 라이선스와 검증 결과를 함께 남긴다. 현재는 링크와 분석만 제공하며 외부 소스나 자산을 배포하지 않는다.

## 분석 범위와 확인 방법

아래 고정 버전 기준으로 저장소의 37개 파일을 인용했다. 두 제품 모두 개발 브랜치와 최신 배포 태그 사이에 차이가 있다. Codealong의 로그 판독기, 사용량 저장, 예약 실행 모듈은 비교한 태그와 파일 내용이 같다. Codex 세션 탐색을 포함한 [codex/mod.rs](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/codex/mod.rs#L1433-L1484)는 파일 내용에 차이가 있어 실행 환경에서 해당 버전을 확인해야 한다.

- [OFFICESTRA 11e96c6](https://github.com/neosp8888-design/officestra/tree/11e96c69a6914f282d5f14fbd5e8378ec4349f2f)와 [v1.7.0](https://github.com/neosp8888-design/officestra/releases/tag/v1.7.0)의 파일을 대조했다. 앞의 Swift 한도 분류기, 질문 분리기와 이벤트 판독기는 동일하다. 인용한 Rust 전달·실행·한도 모듈은 해당 배포 태그에 없다. [Swift 패키지](https://github.com/neosp8888-design/officestra/blob/11e96c69a6914f282d5f14fbd5e8378ec4349f2f/Package.swift#L5-L44)에는 앱 전용 리소스와 다른 의존성이 함께 선언돼 있다.
- [Codealong 946116c](https://github.com/codealong/codealong/tree/946116c5e7a42defd2f6b13131792a2c4a07af57)과 [v0.53.0](https://github.com/codealong/codealong/releases/tag/v0.53.0)의 파일을 대조했다. [Rust 엔진](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/Cargo.toml#L1-L34)은 단독 배포가 꺼져 있고 여러 내부 패키지를 참조한다. 엔진 전체를 의존성으로 추가하는 비용에 비해 첫 시연에서 쓸 기능은 작다.
- [로그 재판독](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/ledger.rs#L1933-L1956), [중복 호출](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/ledger.rs#L1673-L1695), [누락된 일정](https://github.com/codealong/codealong/blob/946116c5e7a42defd2f6b13131792a2c4a07af57/src-tauri/crates/engine/src/schedules/runner.rs#L2159-L2178) 등 기존 테스트의 명세도 읽었다. 이 분석은 정적 검토다. 두 앱을 빌드하거나 테스트를 실행하지 않았다.
- 설치된 Codex CLI 0.174.0에서 생성한 프로토콜 스키마로 실행·중단·한도 조회 항목을 확인했고 Antigravity의 명령 도움말에서 JSON 조회 옵션을 확인했다. 실제 계정의 한도나 소모량, 전체 데스크톱 설정 상속은 검증하지 않았다.
