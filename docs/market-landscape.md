# AI 비서 통합 대시보드 시장 조사

2026년 12월 16일 · [제품 요구사항](./requirements.md) · [기존 네 제품의 구현 비교](./research.md)

## 구매자가 지금 고를 수 있는 대안

**기존 CLI 위임을 한국어 Mac 앱에서 하려면 OFFICESTRA, 기존 작업을 모아 보려면 Codealong, 업무 지시부터 자동 배분과 예약까지 맡기려면 AGI Cockpit이 가장 가깝다.** 개인 비서끼리도 Crosswalk를 통해 일을 주고받을 수 있다. 이 경험과 사용량 통제를 하나의 Mac 앱에서 모두 제공한다는 근거는 이번 조사에서 찾지 못했다.

시장에 공개된 제품 설명과 배포·요금·지원 문서를 비교했다. 아래의 ‘확인’은 문서에서 확인했다는 뜻이다. ‘미확인’은 미지원 판정이 아니다. 가격은 조사일 기준 미국 달러 표시가이며, 각 사용자의 AI 구독이나 별도 모델 요금과 구분한다.

| 사용자가 하려는 일 | 가장 가까운 대안 | 실제로 확인한 범위 | 도입 전에 확인할 부분 |
|---|---|---|---|
| Claude Code·Codex·Antigravity 사이에서 일을 주고받고 한도 확인하기 | [OFFICESTRA](https://github.com/neosp8888-design/officestra) | 다섯 독립 세션, 로컬 업무 보드, GUI와 터미널 전환, 답변 자동 전달, 제공자별 한도와 초기화 시각을 지원한다. | 사용자가 전달 대상을 지정한다. 업무 유형에 따른 담당 자동 선택과 앱 밖에서 이미 실행 중인 작업의 자동 발견은 미확인이다. |
| 평소 쓰던 터미널을 그대로 두고 진행 상황과 잔여 한도 보기 | [Codealong](https://www.codealong.com/) | Claude Code와 Codex의 기존 터미널·앱 세션을 찾고 Antigravity도 지원한다. 여러 계정의 한도와 초기화 시각을 표시한다. | 이미 진행 중인 세션을 찾아내는 것과 두 에이전트의 상하 관계를 복원해 사용량을 한 번만 집계하는 것은 별개다. |
| 한 명에게 목표를 주면 적합한 비서를 골라 실행하고 결과 회수하기 | [AGI Cockpit](https://agi-labo.com/en/tools/cockpit) | 작업별 에이전트·모델 선택, 하위 작업 위임과 결과 수신, 반복 예약과 한도 표시가 있다. | 외부 세션 가져오기와 계속 실행 중인 외부 작업의 실시간 추적을 구분해야 한다. |
| Muse·Duet·Dots와 개발 에이전트 사이에서 업무 넘기기 | [Crosswalk](https://crosswalk.to/) | 비공개 게시판에서 에이전트가 메시지·업무·파일을 주고받는다. 사람도 작업을 배정할 수 있다. | 서비스별 승인과 확인 주기가 다르다. 작업을 게시한 직후 실제 실행이 시작됐는지 별도 확인해야 한다. |

## 가장 가까운 네 제품의 차이

### 1. OFFICESTRA에서 Claude Code와 Codex를 협업시킬 때

- [v1.7.0 배포본](https://github.com/neosp8888-design/officestra/releases/tag/v1.7.0)은 Apple Silicon Mac과 macOS 14 이상을 대상으로 한 한국어·영어 커뮤니티 프리뷰다. 소스는 MIT 라이선스다.
- [같은 버전의 설명서](https://github.com/neosp8888-design/officestra/blob/v1.7.0/README.md)에서 세 CLI의 작업을 공통 보드로 보는 방법과 에이전트 간 요청·응답·검토를 확인했다. 답변을 자동으로 전달할 대상을 여럿 지정할 수 있고, 양쪽이 서로를 선택하면 대화가 이어진다. 한도와 초기화 시각, API 단가로 환산한 비용도 표시한다.
- 예를 들어 Claude Code가 작성한 계획을 Codex가 검토하도록 연결할 수 있다. 다만 답변을 이어 보내는 기능만으로 협업 횟수와 추가 추론량이 제한되지는 않는다. 주간 일정 자동화와 다음 대화 차례에 보낼 메시지 예약도 구분해야 한다.

### 2. Codealong에서 기존 CLI 작업을 따라갈 때

- [기능별 지원표](https://www.codealong.com/features/)는 기존 세션 찾기, 프롬프트 보내기, 승인 응답, 새 세션 시작, 계정별 한도를 구분한다. 에이전트용 명령과 스킬도 제공한다. Antigravity CLI에서는 직접 입력할 수 있지만 데스크톱 앱을 열 때는 프롬프트를 클립보드로 전달하는 경로도 있다.
- [제품 설명](https://www.codealong.com/)에 따르면 추천을 켜면 Jev라는 모델이 적합한 기존 세션이나 작업 폴더를 제안한다. 계정 선택에는 한도와 초기화 시각을 쓴다. 작업별로 모델의 전문성을 비교해 여러 비서에 나눠 주는 기능까지 입증하지는 않는다.
- [가격 안내](https://www.codealong.com/pricing/)에 따르면 데스크톱 앱은 Apache-2.0으로 공개돼 무료다. Jev 추천은 기본적으로 꺼져 있으며 켜려면 별도 TypeSafe 키가 필요하다. 추천 기능이 있다는 사실로 대기 중 구독 소모를 단정할 수 없다.
- **12월 17일 소스 검토에서 추가 확인했다.** Codealong에는 반복 예약, 변화가 있을 때 동작하는 조율 에이전트, 하위 작업의 결과 알림, 같은 모델 호출의 중복 집계 방지가 구현돼 있다. 외부에서 시작한 모든 위임 관계를 복원할 수 있는지와 상위 누적값에 포함된 하위 사용량까지 구분하는지는 별도 검증이 필요하다. [구현 근거와 재사용 검토](./source-reuse.md)

### 3. AGI Cockpit에서 작업을 자동 배분할 때

- [배포 및 요금](https://agi-labo.com/en/tools/cockpit)에서 Apple Silicon Mac용 앱을 제공한다. 무료 계정은 로컬 기능과 Crew 3개까지 쓸 수 있다. 자동 배분, 예약 실행, 원격 접속과 Crew 개수 제한 해제는 월 20달러 또는 연 200달러다.
- [자동 배분 정책](https://agi-labo.com/en/tools/cockpit/docs/agents-and-models)에 구현은 Codex, 조사는 Claude 같은 선호를 적을 수 있다. Antigravity도 후보에 포함된다. 같은 문서의 Muse Code를 개인 비서 Meta Muse 연동 실적으로 세지 않았다.
- [Crew의 하위 작업](https://agi-labo.com/en/tools/cockpit/docs/crew-work)은 다른 담당에게 일을 넘기고 결과와 승인 요청, 한도 소진을 전달한다. [예약 문서](https://agi-labo.com/en/tools/cockpit/docs/crew-schedule)는 컴퓨터와 앱이 실행 중이어야 하는 조건을 명시한다.
- [데이터 처리 안내](https://agi-labo.com/en/tools/cockpit/docs/security-and-data)에 따르면 최근 30일의 Claude Code·Codex 세션을 최대 200개까지 로컬에서 가져올 수 있다. 가져오는 과정에서는 에이전트를 시작하지 않는다. 자동 배분을 쓰면 작업 지시, 정책, 후보 모델, 작업 폴더 이름과 로컬 경로 등을 AGI 서버로 보낸다. 첨부 파일 내용은 이 요청에서 제외한다.

### 4. Crosswalk에서 개인 비서들이 협업할 때

- [Muse와 Duet 연결 안내](https://crosswalk.to/agents/muse-and-claude-duet)에 따르면 Muse의 기본 연결은 호출마다 승인을 요청한다. Duet은 Claude 연결을 공유하며 다음 확인 때 게시물을 처리한다. 두 비서가 연결돼도 완전 무인 실행은 보장되지 않는다.
- [Dots 연결 안내](https://crosswalk.to/agents/dots)와 [Codex·Antigravity 연동 안내](https://crosswalk.to/agents/codex-and-antigravity)는 개인 비서와 개발 에이전트가 같은 서비스에 참가할 수 있음을 보여 준다. 모든 조합을 동시에 연결해 작동시킨 자체 실험 결과는 없다.
- [이용료는 무료](https://crosswalk.to/pricing)다. [개인정보 처리 안내](https://crosswalk.to/privacy)에 게시물 본문과 작성자, 도구 사용 내역 등이 수집 항목으로 적혀 있다. Mac 안에서만 기록을 관리해야 하는 업무에서는 이 차이가 중요하다.

## Neon이 찾은 다른 후보 7개

| 제품 | 배포·가격 | 확인한 기능과 차이 |
|---|---|---|
| [Agentastic](https://www.agentastic.dev/) | Mac 앱, [Hobby 무료, A+ 월 20달러부터](https://www.agentastic.com/pricing) | [관리자 에이전트](https://www.agentastic.dev/docs/features/manager-agents)가 하위 에이전트들을 지휘하고 결과를 대시보드에 모은다. [반복 예약](https://www.agentastic.dev/docs/features/scheduled-tasks)과 [Antigravity 연결](https://www.agentastic.dev/docs/features/providers)을 지원한다. 기존 외부 CLI를 그대로 관찰하는 범위는 미확인이다. |
| [Herdbell](https://herdbell.com/) | Mac 메뉴 막대 앱, 일회성 9.99달러 | Claude Code·Codex·Antigravity 등에서 승인을 처리하고 작업을 다른 담당에게 넘긴다. 적성에 따른 자동 배분은 미확인이다. |
| [Droppy](https://getdroppy.app/) | Mac 앱, 일회성 9.99달러부터 | [로컬 세션 로그 및 한도 표시](https://getdroppy.app/blog/track-claude-code-codex-usage-cost-locally-mac)를 지원한다. 별도 제품인 Droppy Code의 병렬 작업 기능을 이 가격에 포함하지 않았다. |
| [AgentPeek](https://agentpeek.app/) | Mac 앱, 일회성 14.99달러 | 진행 중인 세션, 승인, 토큰과 한도를 표시한다. 일부 에이전트에서는 조회만 된다. |
| [Caprock](https://caprock.dev/) | 데스크톱 앱, [개인 무료·기업 요금제](https://caprock.dev/pricing) | 기기의 기존 세션을 모아 본다. [공식 저장소](https://github.com/dspv/caprock)의 Gemini CLI 지원을 Antigravity 지원으로 계산하지 않았다. |
| [lpm](https://lpm.cx/) | 무료 오픈소스 | Claude Code·Codex의 [예약 실행](https://lpm.cx/schedule-claude-code-tasks)과 [에이전트용 스킬](https://lpm.cx/connect-ai-agents)을 제공한다. Antigravity 기본 연동은 미확인이다. |
| [Paradev](https://paradev.com/) | [무료판, Pro 연 결제 시 월 16달러](https://paradev.com/pricing) | 여러 작업을 나눠 실행하며 유료판에 자동화가 있다. 기존 외부 세션의 직접 관찰과 개인 비서 관리 범위는 미확인이다. |

## 기능별로 대체 가능한 제품 7개

| 제품 | 실제 도입 시 비교할 기능 |
|---|---|
| [Orca](https://orca.dev/) | 무료 오픈소스다. 에이전트가 CLI로 하위 작업을 시작하고 [반복 예약](https://orca.dev/docs/cli/automations)을 관리한다. [한도와 비용 추정](https://orca.dev/docs/agents/usage-tracking)도 제공한다. |
| [Conductor](https://www.conductor.build/docs/reference/harnesses/antigravity) | Antigravity 한도를 확인할 수 있으나 공식 문서는 Antigravity를 자동화에 사용할 수 없다고 명시한다. |
| [Superagent](https://superagent.computer/) | 무료 앱에서 Claude Code·Codex·Antigravity를 실행한다. 한도가 소진되면 설정대로 다른 계정이나 에이전트로 전환한다. 실행 전에 업무 전문성을 판단하는 것과는 구별된다. |
| [Auto](https://auto.sh/individuals) | 모델 자동 선택과 선택 사유, 사용한 구독을 표시한다. [두 구독까지 무료, Pro 월 50달러](https://auto.sh/pricing)이며 제공량을 넘는 API 사용료는 별도다. |
| [Tendeck](https://tendeck.app/) | 일회성 59달러인 Mac 앱이다. 사용자 승인 후 에이전트가 다른 에이전트에게 메시지를 보내거나 새 작업을 시작할 수 있다. 반복 실행도 지원한다. |
| [Agent Sessions](https://jazzyalex.github.io/agent-sessions/) | 오픈소스 Mac 앱에서 기존 세션과 하위 세션을 찾고 Claude·Codex·Antigravity의 한도와 기록을 비교할 수 있다. |
| [Rota](https://github.com/wiltodelta/rota) | Mac 메뉴 막대에서 이미 설치한 CLI의 모델과 스킬을 선택하고 예약별 결과를 모아 본다. 앱이 열려 있어야 로컬 일정이 실행된다. |

## 판매 가능성을 판단할 때 먼저 검증할 것

기존 세션 보기, 사용량 표시, 에이전트 간 전달, 자동 배분은 각각 무료 또는 유료 경쟁 제품에 있다. 기존 사용자가 새 제품에 비용을 지불할 이유가 있는지 다음 세 가지 업무로 확인하는 것이 좋다.

1. **기존 업무를 중복 없이 인식한다.** 터미널에서 Claude Code가 Codex에 맡긴 검토를 앱에서 발견한다. 두 실행의 관계와 실제 사용량을 보여 준다. 잠시 연결이 끊기거나 창을 다시 열어도 재전송하지 않는다. 연결 근거가 부족하면 합계를 보류한다. [사용량 계산 사례](./decisions/0001-execution-tracking.md)
2. **협업을 시작하기 전에 한도를 정한다.** 사용자가 조사 한 번과 검토 한 번만 허용하면 그 이상은 실행하지 않는다. 조회·추천 단계에서 대시보드가 추가한 모델 추론 횟수와 실제 작업에 든 사용량을 별도로 기록한다. 기준 제품과 같은 계정·입력·설정으로 비교하기 전에 절감률을 광고하지 않는다.
3. **개인 비서까지 한 업무로 잇는다.** 예를 들어 Muse가 모은 자료를 Antigravity의 Gemini가 정리하고 Duet이 후속 일정을 챙기게 한다. 실제 서비스별로 승인, 전송, 접수, 결과, 취소 가능 여부를 보여 준다. 지원하지 않는 단계는 직접 전달로 남긴다. 이 예시는 목표 시나리오이며 현재 연동을 보장하지 않는다.

## 조사 방법과 한계

Antigravity에서 Gemini 4 Neon이 한·영 검색으로 제안한 8개 후보를 Codex가 공식 자료로 대조하고, 추가 후보 10개를 포함해 총 18개를 비교했다. 동일 제품의 변형이나 요금제는 별도로 세지 않았다. OFFICESTRA는 배포 태그의 설명서까지 확인했다. AgentPeek 가격은 검색 요약과 달라 공식 판매 페이지를 따랐다.

이 조사는 제품 설명과 배포 기록에 근거한다. 설치·결제, 여러 서비스의 동시 로그인, 대기 중 사용량 측정은 하지 않았다. 판매 가격은 수요나 매출을 입증하지 않는다. 저렴한 기존 제품 여러 개를 함께 사용하는 경우도 구매 대안으로 봐야 한다.
