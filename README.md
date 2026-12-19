# <img src="Assets/AppIcon.png" width="56" height="56" alt="" align="center"> Moa

한국어 · [English](README.en.md)

Moa는 Mac에서 개인 비서의 작업과 전달을 보여줍니다. Dots 대화에서 일을 맡기고 답을 받습니다.

- **Dots · Muse · Duet** 아래에서 맡은 일과 진행 상태를 확인합니다. 움직이는 테두리는 현재 작업 중인 비서를, 비서 사이의 점은 Dots와 Muse의 전달 방향을 나타냅니다.
- **최근 전달**에는 개인 비서 간 전달 결과가 최대 세 건 표시됩니다. 공유 게시물과 메일은 본문을 표시하지 않습니다.
- **비서 연결**은 톱니바퀴나 `⌘,`로 엽니다. 대화 주소와 프로필, 자동 전달 출처, 확인 시각과 권한 상태를 관리합니다.

## 실행

macOS 14 이상과 Swift 5.9 이상의 Apple 개발 도구가 필요합니다. Apple Silicon에서 Swift 6.4.4로 확인했습니다. 기존 Moa를 종료한 뒤 저장소 루트에서 실행합니다.

```sh
Scripts/native.sh check --legacy-driver
Scripts/native.sh build --legacy-driver
open ".codex/work/Moa.app"
```

확인한 Mac에서는 기본 Swift 드라이버가 종료돼 호환 옵션을 썼습니다. 일반적인 환경에서는 `--legacy-driver`를 생략합니다. 앱을 빌드 위치에 두세요. 외장 디스크를 쓰는 경우 macOS의 이동식 볼륨 접근 허용이 필요합니다.

처음 소스를 빌드할 때는 인증서 없이 임시 서명으로 실행할 수 있습니다. 이 방식은 업데이트 때 손쉬운 사용 권한이 풀릴 수 있습니다. 본인의 Developer ID Application 인증서가 있으면 처음 한 번 `Scripts/native.sh build --developer-id --legacy-driver`로 서명하세요. 이때 권한을 다시 허용해야 할 수 있습니다.

이후 같은 폴더에서 일반 빌드를 실행하면 기존 Moa의 개발자 팀과 앱 식별자를 확인합니다. 일치하는 서명 인증서가 하나이고 [macOS가 앱을 식별하는 조건](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)이 유지될 때만 앱을 교체합니다. 인증서와 개인 키는 키체인에 두세요. [공개 배포용 공증](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)은 이 로컬 빌드에 포함되지 않습니다.

## Dots에게 맡기기

[Moa 개인 비서 스킬](.agents/skills/moa-assistants/SKILL.md)을 설치하고 [Dots에 이 Mac을 연결](https://help.openai.com/en/articles/20001530-getting-started-with-your-dot)합니다. Dots와 Muse에 각각 로그인한 에고라이트 프로필 이름을 지정합니다. 스킬 폴더는 프로젝트 안에 두고 사용자 스킬 경로에 연결합니다.

```sh
mkdir -p "$HOME/.agents/skills"
ln -s "$PWD/.agents/skills/moa-assistants" "$HOME/.agents/skills/moa-assistants"
```

Dots 대화에서 “Muse에게 이번 주 인스타그램 동향을 조사해 달라고 해 줘”라고 요청합니다. Dots가 보낼 문구를 보여주면 10분 안에 같은 대화에서 **응** 또는 **확인**으로 답합니다. Moa는 대화와 문구가 일치할 때 한 번만 전송합니다. 답변은 Dots가 알려줍니다. 기존 자동 소식과 Duet 메일은 별도로 설정한 수신 경로를 따릅니다.

## 자동 전달

- **Muse**에서 예약한 소식과 공유 게시물은 출처를 켠 시점 이후부터 확인합니다. Moa가 실행 중이면 15분마다 확인합니다. `Scripts/morning.sh enable`은 Mac 현지 시각 오전 9시 5분에 Moa를 백그라운드로 엽니다. 해제하려면 `Scripts/morning.sh disable`을 실행합니다.
- **Duet**에서 만든 메일 요약은 macOS 손쉬운 사용 권한으로 지정한 전용 창에서 읽습니다. [Duet Gmail 설정](docs/handoffs.md#duet-gmail-요약)과 백그라운드 확인은 별도입니다. 메일이 없으면 전달하지 않습니다.
- **Dots**는 전달된 내용이 왜 중요한지 설명하고 근거가 있는 할 일과 기한을 짚습니다. [하루 복기](docs/handoffs.md#하루-복기)를 켜면 한국 시간 밤 9시에 지난 24시간의 메일·소식·위임 결과와 내일 할 일을 같은 대화에서 정리합니다.
- 연결이 변경되거나 수신을 확인할 수 없으면 전달을 보류합니다. 과거 요청을 자동으로 재전송하지 않습니다. 연결을 바꾸면 자동 전달 대상도 다시 확인하세요.

## 모델 위임

[등록 방법](docs/handoffs.md#모든-로컬-프로젝트에서-사용하기) · [위임 스킬](.agents/skills/assistant-dashboard/SKILL.md)

Codex, Claude Code, Antigravity의 Gemini는 위임 작업을 수행할 때만 표시됩니다. Moa를 실행한 상태에서 메인 대화의 MCP 승인 양식으로 요청과 대상을 확인합니다. 양식을 지원하지 않는 세션에서는 전송을 중단합니다. 실행 도중 별도 도구 권한이 필요하면 Moa에서 한 번 허용하거나 거절할 수 있습니다.

자동 배분은 작업별 벤치마크와 구독 잔여 한도를 확인합니다. 상태와 사용량, 결과는 같은 요청 ID로 조회합니다. Moa는 다른 프로젝트의 대화를 상시 수집하지 않습니다. 기존 대화와 설정은 `.codex/work/DashboardData/`에 보관합니다. 개인 자료가 들어 있는 `.codex/` 폴더는 공유하지 마세요.

## 이전 버전과 개발 기록

아래 문서의 프로젝트별 채팅과 계정·사용량 화면은 초기 버전의 기록입니다.

- [PRD v0.12와 인수 기준 28개](docs/requirements.md)
- [MVP 개발 순서와 예상 일정](docs/mvp-plan.md)
- [개발 단계별로 결정할 사항과 추천안](docs/mvp-decisions.md)
- [OFFICESTRA·Codealong에서 재사용할 코드와 직접 개발할 기능](docs/source-reuse.md)
- [유사 제품 18개의 지원 범위와 가격 비교](docs/market-landscape.md)
- [Orca, Oh My OpenAgent, Conductor, CodexBar 구현 비교](docs/research.md)
- [설계 제안 0001 · 같은 실행을 두 번 세지 않는 방법](docs/decisions/0001-execution-tracking.md)
- [기여와 변경 기록 작성 방법](CONTRIBUTING.md)

## 라이선스

이 프로젝트는 [Apache License 2.0](LICENSE)을 적용합니다. 앱은 개인에게 무료로 제공할 계획입니다. 연결하는 AI 서비스의 이용료와 구독 한도는 각 서비스가 정합니다.
