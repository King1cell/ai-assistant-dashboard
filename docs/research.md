# AI 비서 대시보드와 유사한 앱 4종의 구현 비교

2026-12-15 · 공개 소스와 공식 문서를 기준으로 검토한 설계 대안

## 결론

**첫 버전에서 가장 중요한 구분은 ‘보고 있는 작업’과 ‘앱이 새로 시작한 작업’이다.** Claude Code에서 이미 Codex와 Gemini에 일을 맡겼다면 앱은 진행 기록만 보여 준다. 앱에서 새 일을 맡길 때만 실행을 시작한다. 이 구분을 지키면 대시보드를 열 때마다 에이전트를 다시 부르거나 같은 작업을 두 번 실행하는 문제를 줄일 수 있다.

| 참고 제품 | 실제로 해결한 문제 | 우리 앱에 적용할 제안 |
|---|---|---|
| [Orca](https://orca.dev/docs/agents/native-chat) | 새 채팅과 기존 터미널 작업을 한 데스크톱 앱에서 관리 | 새 작업은 대화로 시작하고, 기존 CLI 작업은 진행 상태를 받아서 표시 |
| [Oh My OpenAgent](https://github.com/code-yeongyu/oh-my-openagent/blob/dev/docs/reference/configuration.md) | 업무 유형별 후보 선택과 위임 | 사용할 수 있는 후보를 먼저 좁히고, 한 모델로 끝낼 수 있으면 추가 위임 생략 |
| [Conductor](https://www.conductor.build/docs/concepts/parallel-agents) | 여러 에이전트가 수정하는 파일과 검토 범위 관리 | 업무 하나에 대화·파일·결과를 묶고, 독립적인 코드 변경만 작업 공간 분리 |
| [CodexBar](https://github.com/steipete/CodexBar/blob/main/docs/dashboard-api.md) | 서로 다른 서비스의 한도와 초기화 시각을 한 화면에 표시 | 최근 확인한 값부터 보여 주고, 조회 시각과 공유 한도 표시 |

## 1. Orca는 터미널을 보지 않아도 진행 상황을 어떻게 아는가

공개 저장소의 [앱 의존성](https://github.com/stablyai/orca/blob/main/package.json)에는 Electron·React, 터미널을 실행하는 `node-pty`, 화면에 표시하는 xterm이 포함된다. [채팅 문서](https://orca.dev/docs/agents/native-chat)에 따르면 지원되는 새 대화는 에이전트와 직접 통신하고 앱이 세션 상태를 보관한다. 기존 터미널 대화는 원래 방식으로 유지한다.

기존 세션에서는 터미널 제목 변경 신호와 에이전트가 내보내는 실행 알림을 조합해 작업 중·승인 대기·유휴 상태 등을 표시한다. 별도로 일을 나눠 맡길 때는 전체 요청, 해야 할 일, 실제 실행 시도를 나눠 관리한다. 완료 알림에 작업과 실행 시도의 식별 번호를 함께 사용한다. [세션 상태 판별](https://orca.dev/docs/model/agents-sessions) · [작업과 실행 시도 관리](https://orca.dev/docs/cli/orchestration)

**적용 제안** — 원래 요청을 열면 담당별 진행 상황과 결과가 함께 보이게 한다. 같은 작업을 다시 시도해도 이전 시도의 늦은 완료 알림이 새 시도를 완료 처리하지 않도록 한다. 상태 신호만 있고 결과를 받지 못했다면 ‘결과 미확인’으로 남긴다. Orca 문서가 설명하는 범위는 Orca가 관리하는 세션이다. 별도 터미널에서 시작한 모든 작업을 자동으로 찾아 연결할 수 있다는 근거는 없다.

**사용량을 결정하는 차이** — Orca의 Claude·Codex 채팅은 한도 초기화 시각을 알 때 자동으로 이어가는 옵션이 기본으로 켜져 있다고 안내한다. 이 경우 초기화 후 실제 후속 요청을 보낸다. 한편 [잔여 한도 조회](https://orca.dev/docs/agents/usage-tracking)는 별도 동작이다. 우리 앱은 한도가 돌아오면 알림만 주고, 미리 허용한 경우에만 재개하는 편이 사용량을 통제하기에 적합하다. [Orca의 자동 재개 설명](https://orca.dev/docs/agents/native-chat)

## 2. OmO는 어떤 모델에 맡길지 어떻게 정하는가

OpenCode용 구현에서는 상위 에이전트가 작업 유형을 고른다. 이후 [`resolveCategoryConfig`](https://github.com/code-yeongyu/oh-my-openagent/blob/a51eaee7a8513076c19fd0adf043beaba25175c1/packages/omo-opencode/src/tools/delegate-task/categories.ts#L56-L135)가 사용자가 비활성화한 유형과 사용할 수 없는 후보를 거른다. 모델을 결정할 때는 사용자 지정, 유형별 기본값, 시스템 기본값 순으로 반영한다.

[설정 문서](https://github.com/code-yeongyu/oh-my-openagent/blob/dev/docs/reference/configuration.md)는 전체·공급자·모델별 동시 실행 제한과 오류 후 대체 모델 실행을 구분한다. 확인한 OpenCode 설정 표에서 실행 도중 대체 모델을 부르는 `runtime_fallback.enabled`의 기본값은 꺼짐이다. 모든 OmO 실행에서 자동 재시도가 발생한다고 일반화할 근거는 없다.

**적용 제안** — 기존 에이전트가 ‘공식 문서 조사’라고 정해 줬다면 그 분류를 그대로 쓴다. 앱은 실제 접근 권한, 사용 가능한 모델, 남은 한도와 프로젝트 선호 순서를 비교한다. 원래 앱의 모델·추론 강도를 바꾸지 않는다. 조건을 충족하는 담당이 없으면 부족한 기능을 표시한다. 동시에 한 명씩만 실행해도 순차 재시도는 누적될 수 있으므로 추가 실행 횟수를 따로 제한한다.

## 3. Conductor는 여러 작업의 파일과 결과를 어떻게 분리하는가

[공식 작업 공간 안내](https://www.conductor.build/docs/concepts/git-worktrees)에 따르면 같은 Git 저장소에서 별도 브랜치와 작업 폴더를 만드는 Git worktree를 이용한다. 독립적으로 반영할 변경은 작업 공간을 분리하고, 같은 코드 상태를 봐야 하는 협업은 한 공간에서 진행할 수 있다. [병렬 작업 기준](https://www.conductor.build/docs/concepts/parallel-agents)

Conductor는 [Claude Code](https://www.conductor.build/docs/reference/harnesses/claude-code), [Codex](https://www.conductor.build/docs/reference/harnesses/codex), [Antigravity](https://www.conductor.build/docs/reference/harnesses/antigravity)에서 자체 관리하는 실행 파일과 사용자가 설치한 실행 파일을 선택할 수 있게 한다. Antigravity의 경우 조사 시점 문서에 추론 강도 조절을 지원하지만 스킬은 지원하지 않는다고 명시돼 있다. 실행 파일을 연결했다는 사실만으로 원래 앱의 기능과 설정이 모두 유지된다고 볼 수 없다.

**적용 제안** — 하나의 업무에 대화, 산출물, 승인 내역과 사용량을 묶는다. 회의록 정리나 자료 조사는 같은 작업 안에서 처리하고, 서로 다른 코드 변경을 독립적으로 검토해야 할 때만 작업 폴더 분리를 고려한다. Conductor의 내부 통신 방식과 화면 프레임워크는 이번에 확인한 공개 문서만으로 판단하지 않았다.

## 4. CodexBar는 한도를 어떻게 읽고 언제 갱신하는가

CodexBar는 macOS에서 서비스별 수집 결과를 공통 형식으로 제공한다. [대시보드 문서](https://github.com/steipete/CodexBar/blob/main/docs/dashboard-api.md)는 마지막으로 성공한 결과를 먼저 표시하는 방식을 설명한다. [Swift 갱신 코드](https://github.com/steipete/CodexBar/blob/1a9a8cba8b445d351b10a263bbe7317e8b0cd486/Sources/CodexBar/UsageStore/UsageStore%2BResetBoundaryRefresh.swift#L10-L112)는 다음 정기 갱신 시각과 한도 초기화 시각을 비교하고, 이미 갱신 중인지 확인한다.

| 대상 | 확인한 구현 | 우리 앱에 적합한 경로 |
|---|---|---|
| Codex | [CodexBar 소스](https://github.com/steipete/CodexBar/blob/1a9a8cba8b445d351b10a263bbe7317e8b0cd486/Sources/CodexBarCore/UsageFetcher.swift#L1068-L1078)와 [Orca 소스](https://github.com/stablyai/orca/blob/ad85c5376c1e9792504544b1e7aa8464587570b6/src/main/rate-limits/providers/codex/codex-rpc-rate-limit-probe.ts#L258-L271)에 계정 한도 전용 조회가 있다. | Codex App Server의 `account/rateLimits/read`로 확인한다. 개별 작업의 토큰 기록과 구분한다. |
| Claude Code | [CodexBar](https://github.com/steipete/CodexBar/blob/main/docs/claude.md)는 여러 조회 경로를 지원한다. [Orca](https://orca.dev/docs/agents/usage-tracking)는 주기적 조회를 끄면 지원되는 세션의 상태 표시줄 데이터를 사용할 수 있다. | 기존 [상태 표시줄 데이터](https://code.claude.com/docs/en/statusline)를 이용할 수 있을 때만 읽는다. 사용자의 기존 표시줄 설정을 교체하지 않는다. |
| Gemini | [CodexBar의 Antigravity 문서](https://github.com/steipete/CodexBar/blob/1a9a8cba8b445d351b10a263bbe7317e8b0cd486/docs/antigravity.md#L11-L38)는 전용 조회 명령, 사용자가 연결한 상태 표시줄 기록, 오프라인 대화 수를 구분한다. | [Antigravity 공식 명령](https://antigravity.google/docs/cli/commands/usage/) `agy usage --json`으로 모델 그룹별 한도를 조회한다. 대화 수를 남은 한도로 환산하지 않는다. |

**문서와 코드가 달랐던 지점** — [Orca 사용량 안내](https://orca.dev/docs/agents/usage-tracking)는 `agy -p /usage`를 소개한다. [버전별 명령 선택 코드](https://github.com/stablyai/orca/blob/ad85c5376c1e9792504544b1e7aa8464587570b6/src/main/rate-limits/providers/antigravity/antigravity-usage-command.ts#L4-L30)는 1.5.22 이상에서 전용 `usage` 명령을 사용한다. 전용 조회에 실패하면 이전 값과 확인 시각을 남기고, 모델에게 잔여량을 묻는 방식으로 재시도하지 않는 것을 권한다.

## 기존 데스크톱 설정을 따르려면

- **Claude Code**는 로컬 터미널과 데스크톱 앱이 같은 설정 파일을 읽는다고 명시한다. 이 설명을 Claude Duet이나 모든 클라우드 세션에 확대 적용하지 않는다. [Claude Code 설정 범위](https://code.claude.com/docs/en/settings)
- **Codex**는 실행 옵션과 신뢰한 프로젝트의 설정이 사용자 기본값보다 우선한다. 앱이 별도 실행 옵션을 덧붙이지 않고 같은 프로젝트를 기준으로 동작하는지 확인해야 한다. [Codex 설정 우선순위](https://developers.openai.com/codex/config-basic/)
- **Antigravity**는 CLI용 설정 파일과 실행 시 덮어쓸 수 있는 옵션을 문서화했다. 데스크톱과 CLI의 모든 설정이 동기화된다는 근거는 확인하지 못했다. Gemini를 맡길 때 실행 도구와 실제 모델을 따로 확인해야 한다. [Antigravity CLI 설정](https://antigravity.google/docs/cli/using/)

## 구현 전에 먼저 확인할 세 가지

1. **보기만 했을 때** 예정된 실행이 없는 상태로 앱을 열고 작업 목록과 한도를 갱신한다. 모델 추론 요청과 한도 조회 요청을 분리해 기록한다. 목표는 앱이 추가한 추론 요청 0건이다.
2. **한 모델에 맡겼을 때** 같은 설정과 자료로 직접 실행한 경우와 비교한다. 앱이 몰래 추가한 분류·요약·재시도 요청이 없는지 확인한다. 토큰 수가 다르면 입력 차이와 도구 내부 호출을 구분한다.
3. **연결이 끊겼을 때** 이전 작업을 재실행하지 않고 상태를 복구하는지 본다. 한도 초기화와 앱 재시작은 그 자체로 실행 허가가 되지 않는다.

이번 조사는 소스와 문서 검토에 한정했다. 네 제품을 설치해 동일한 작업으로 구독 소모량을 실측하지 않았다. [Anthropic](https://code.claude.com/docs/en/costs)과 [OpenAI](https://developers.openai.com/api/docs/guides/deployment-checklist)는 여러 에이전트를 쓰면 토큰 소비가 늘어날 수 있다고 설명한다. 이를 근거로 특정 앱을 켜 두기만 해도 한도가 빨리 닳는다거나, 반대로 모든 조회 경로의 추가 추론이 항상 0건이라고 단정할 수 없다.
