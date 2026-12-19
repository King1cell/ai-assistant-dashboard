# <img src="Assets/AppIcon.png" width="56" height="56" alt="" align="center"> Moa

[한국어](README.md) · English

Keep a separate chat history for each project on your Mac. Assign work to Claude Code, Codex or Gemini and track progress, token usage and quota alongside the conversation.

**[Four handoff routes verified](docs/handoffs.md)** · [Validation notes in Korean](docs/demo-validation.md) · [Milestones](docs/mvp-plan.md)

## Build and run

Use macOS 14 or later with Apple developer tools and Swift 5.9 or later. Run these commands at the repository root.

```sh
Scripts/native.sh check --legacy-driver
Scripts/native.sh build --legacy-driver
open ".codex/work/Moa.app"
```

On the tested Apple Silicon Mac, the default driver stopped before compilation with Swift 6.4.4. The compatibility flag worked there. Omit `--legacy-driver` on a working default toolchain. Keep the ad hoc signed app in its build folder. macOS may ask for permission to access a removable volume.

## Accounts & subscriptions

Open **Accounts & subscriptions** from the sidebar or press `⌘,`. Check existing sessions or use **Sign in** to start the official browser flow. Signing in again may change the account shared with other apps. The local Codex runner, Claude Code and Antigravity CLI must be installed for their respective routes.

The app checks ChatGPT, Claude subscription and Google OAuth access before submitting. It holds requests if it detects API billing or cannot verify the route. Provider overage and credit settings remain unchanged. [Account checks in Korean](docs/handoffs.md#계정-및-구독)

## Try it

While Moa sends or runs a task, the **Progress** heading shows the same static icon as the Dock.

- **Preview** shows sample tasks with light and dark appearances without connecting an account.
- Start in **General** or add folders with `⌘O`. Open **New chat** with `⌘N` or the **+** next to a project. Search messages with `⌘F`. The app restores the last conversation for each project. Unsent drafts and attachments stay in memory until you quit.
- **Auto assign** ranks supported model and reasoning effort combinations with available quota across nine task categories. Review the choice and its score before sending. The selection applies to this task only. To select a lead manually, open **Choose lead**, choose a model, adjust its reasoning slider when available and press **Apply to this chat**. Review permissions before sending. [Routing rules and sources](docs/handoffs.md#메인-선택)
- **Accounts & subscriptions → Benchmarks** accepts an optional [Artificial Analysis free Data API key](https://artificialanalysis.ai/api-key-management-redirect) in macOS Keychain. The key is only used for backup coding scores. The app refreshes [BenchLeader MCP](https://www.benchleader.com/mcp) and [Arena](https://arena.ai/blog/arena-leaderboard-dataset) daily without a key. BenchLeader receives only public model family names, model IDs and reasoning levels. No prompts or project files are sent to ranking sites.
- Chat and task details render Markdown headings, emphasis, lists, tables, code and web links. Scroll wide tables and code horizontally. **Copy response** copies the original Markdown.
- Press `Enter` to review the message and settings, then **Assign** to send once in the default mode. Reviewing a Codex request opens or resumes a session. Runs use your subscription. Select **New session** to start fresh. When switching assistants, **Include the previous response** is optional and off by default.
- Turn on **Auto team** and choose a lead or keep **Auto assign**. Check the allowed helpers and their remaining quota before sending. The lead answers alone in one turn or delegates to one or two helpers and reviews the results in the same session. The dashboard sends up to four turns. Dots and Muse require separate consent on each request.
- Choose **Plan collaboration…** in the assistant menu. Each of two or three lines becomes an editable step. Choose each assistant and which earlier answers to include. **Save plan** sends nothing. Use **Review remaining** to approve the listed steps together or **Review this step** to run one. Each step runs at most once. [Live team and permission checks in Korean](docs/handoffs.md#협업과-도구-권한)
- Select a task on the right to find its message. Usage and auxiliary sessions are shown separately. Use `⌥⌘I` to toggle the panel and `⌘R` to refresh quota. Filter **All tasks** by project to inspect activity across chats.
- Try **Manage projects → Sample project** or select `Examples` if already connected. Choose **+ → Sample notes** in a new chat. You can attach a UTF-8 text or Markdown file of up to 64 KB inside a connected project. General uses `.codex/work/General/`.

[Live session checks for three assistants (Korean)](docs/handoffs.md#대화-재개-검증)

The app uses the Codex executable bundled with the desktop app and requires ChatGPT sign-in. Each provider may run previously allowed tools without prompting. The app offers a one-time decision when the provider requests it. Claude Code uses its signed-in CLI. Gemini execution and quota checks go through Antigravity only. Select **Claude Duet · Mac app** and **Open draft in Duet** to hand off a draft through the installed Mac app. Review and send it there, then mark it as sent and register the answer in the dashboard. Opening the app does not enable report collection or forwarding. If the macOS service is unavailable, use **Copy request**.

**Stop and recover** · Wait for **Stopped** before sending a follow-up with **Resume**. An unconfirmed stop can mean the task is still running. Use **Check receipt** for Codex or **Find existing answer** for Claude Code and Gemini to look up a missing reply without submitting again. [Live checks in Korean](docs/handoffs.md#실행-중지와-복구)

Filter **Usage** by project, period and model. Tasks, auxiliary calls and terminal sessions have separate totals. Terminal usage covers only the latest response per observed session. Unresolved counts and missing reports stay out of token totals.

The dashboard shows remaining five-hour, weekly and model-specific allowances from Claude Code’s [`/usage` report](https://code.claude.com/docs/en/agent-sdk/typescript#sdkusagereport). Missing reports stay unknown. For Claude Code and Codex sessions it launches, the dashboard sets `OBSIDIAN_LOG_HOOK=1` so compatible session loggers skip the extra summary. It leaves other apps and their settings unchanged.

Local SQLite data lives under `.codex/work/DashboardData/`. The app retains external session metadata for 30 days. Turn off observation or clear external history per folder under **Manage projects**. Requests and results saved through the app can be deleted separately. Keep this unencrypted database private.

See [user-wide setup](docs/handoffs.md#모든-로컬-프로젝트에서-사용하기) for new local sessions. The first handoff can connect a new project with external chat observation turned off.

The [project skill](.agents/skills/assistant-dashboard/SKILL.md) and [local MCP server](docs/handoffs.md#스킬과-mcp) let Codex, Claude Code and Antigravity delegate to one automatic worker or up to three named recipients. Check progress, reported usage and results in the original session without screen sharing. In a client that supports MCP forms, confirm the project, recipients and exact task once in the main conversation. Keep the app running. For other clients and direct CLI requests, review pending items under **Needs attention**. Quit the previous app before rebuilding the app and CLI together. Only one direct assignment runs at a time. There are no automatic retries.

An animated ring marks active assistants. **Assistant settings** stores names, pictures, instructions and links locally. **Usage → Auxiliary** separates recognised Obsidian logging sessions. Recommendations use cached scores and local rules. Unattended routing and weekly scheduling are planned.

**Usage** · In one matched comparison, both the app and a direct Codex request used 21,914 input tokens. Local session hooks can independently invoke other assistants. See [measurements and limitations](docs/demo-validation.md).

## Ask your dot

Install the [Moa assistant skill](.agents/skills/moa-assistants/SKILL.md) and [connect this Mac to your dot](https://help.openai.com/en/articles/20001530-getting-started-with-your-dot). Set an explicit signed-in Ego Lite profile for both Dots and Muse. From the project root, link the skill into your user skills directory.

```sh
mkdir -p "$HOME/.agents/skills"
ln -s "$PWD/.agents/skills/moa-assistants" "$HOME/.agents/skills/moa-assistants"
```

Ask your dot to have Muse research a topic. Review the exact message and reply **yes** in that conversation within ten minutes. Moa checks the conversation and message before sending once. Your dot returns the answer. Scheduled updates and Duet reports use their existing subscriptions.

## Chat with Muse and Dots

In **Assistant settings**, enter the exact name of a signed-in Ego Lite profile for Muse and a specific Dots conversation link. Dots uses the default Ego Lite profile if its profile field is blank. Select the assistant in the composer, review the message and press **Send**. Projects have separate local histories. Messages to the same linked assistant share the remote conversation across projects. Use **Find existing answer** to look up an uncertain reply without resending.

Enable **Sync original profile** in **Assistant settings** for each linked assistant and save. The app reads the name, avatar and instructions every 15 minutes while open. Select **Sync now** to refresh immediately. Animated avatars play when available. A failed refresh preserves the last complete profile. Profile refreshes send no chat messages.

Open the lead assistant’s **inbox** in the sidebar and enable individual sources. While open, the app checks every 15 minutes. **Check now** runs the same check immediately. Keywords and links identify new Instagram and Threads updates and shared posts. Dots receives the original text. **General → Inbox** shows the source, text and delivery status. Forwarding may consume Dots quota. Web token counts are unknown. The optional [Duet Gmail relay](docs/handoffs.md#duet-gmail-요약) reads summaries from a dedicated Mac window with Accessibility access. An optional per-user login agent can restore the Duet window and check for summaries every 15 minutes without opening the dashboard UI. The separate web report feed still needs live verification. [Setup and validation in Korean](docs/handoffs.md#개인-비서)

Choose **Shared posts** in the inbox to browse photos and reels shared with Muse. Use **View posts** in a message to open its linked media. The viewer uses a temporary web session. Choose **Open original** if the site requires sign-in.

Schedule a recurring briefing in Muse and enable the corresponding source in the dashboard. After building, `Scripts/morning.sh enable` optionally registers a per-user macOS LaunchAgent to open the dashboard in the background at 09:05 local time if closed. Run `Scripts/morning.sh disable` to remove that registration. Manage the research schedule separately in Muse.

## Project documents

The detailed documents are in Korean.

- [Product requirements v0.12 and 28 acceptance criteria](docs/requirements.md)
- [MVP milestones and effort estimates](docs/mvp-plan.md)
- [Open decisions and recommendations](docs/mvp-decisions.md)
- [Code reuse and implementation choices for OFFICESTRA and Codealong](docs/source-reuse.md)
- [Comparison of 18 products](docs/market-landscape.md)
- [Implementation notes on Orca, Oh My OpenAgent, Conductor, and CodexBar](docs/research.md)
- [Design proposal 0001 on counting a run only once](docs/decisions/0001-execution-tracking.md)
- [Contribution guide](CONTRIBUTING.md)

For feedback, describe the workflow with fictional data. Keep credentials, real conversations, session logs, and personal paths out of issues and pull requests.

## License

The project uses the [Apache License 2.0](LICENSE). We plan to offer the app free for personal use. Connected AI services set their own fees and limits.
