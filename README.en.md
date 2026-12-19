# <img src="Assets/AppIcon.png" width="56" height="56" alt="" align="center"> Moa

[한국어](README.md) · English

Moa is a small Mac window for personal assistant handoffs. Ask your dot to delegate a task and receive the answer in the same conversation.

- **Dots, Muse and Duet** show their current task and status. The active assistant has a moving border. Dots between two avatars follow the direction of the handoff.
- **Recent handoffs** shows up to three outcomes. Mail and shared post bodies stay out of the window.
- **Connections** opens from the gear or `⌘,`. Check conversation links, profile sync, forwarding sources, last checks and permissions.

## Build and run

Use macOS 14 or later and Apple's Swift development tools. Quit the previous build first. Keep the app in its build directory. Omit the legacy driver flag when using the standard Swift driver.

```sh
Scripts/native.sh check --legacy-driver
Scripts/native.sh build --legacy-driver
open ".codex/work/Moa.app"
```

A fresh checkout uses an ad hoc signature without a developer account. With your own Developer ID Application certificate, run `Scripts/native.sh build --developer-id --legacy-driver` once. Grant Accessibility on your Mac when prompted. Subsequent builds in the same folder require one matching signing identity and the same [designated requirement](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements). Keep keys in Keychain. [Notarization for distribution](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) is a separate step.

## Ask your dot

Install the [Moa assistant skill](.agents/skills/moa-assistants/SKILL.md) and [connect this Mac to your dot](https://help.openai.com/en/articles/20001530-getting-started-with-your-dot). Set an explicit signed-in Ego Lite profile for both Dots and Muse. From the project root, link the skill into your user skills directory.

```sh
mkdir -p "$HOME/.agents/skills"
ln -s "$PWD/.agents/skills/moa-assistants" "$HOME/.agents/skills/moa-assistants"
```

Ask your dot to have Muse research a topic. Review the exact message and reply **yes** in that conversation within ten minutes. Moa checks the conversation and message before sending once. Your dot returns the answer. Scheduled updates and Duet reports use their existing subscriptions.

## Automatic updates

Enable each Muse source to start from its latest item. Moa checks for new items every 15 minutes while running. `Scripts/morning.sh enable` schedules a background launch at 09:05 local time. Run `Scripts/morning.sh disable` to remove it. The research schedule lives in Muse.

[Duet mail summaries](docs/handoffs.md#duet-gmail-요약) use a dedicated window and macOS Accessibility permission. Background checks are configured separately. Moa skips empty reports, pauses when a destination changes and never resubmits old requests.

Your dot explains the significance of each report and identifies relevant actions and deadlines. To enable a daily review at 21:00 Korea time, quit Moa and run `Scripts/native.sh duet-mail review-enable --legacy-driver`. Use `review-disable` to stop it. The review covers the previous 24 hours of confirmed mail summaries, Muse updates and tasks delegated by this dot, then lists tomorrow's priorities. It sends one short update even on quiet days. To run while Moa is closed, enable the shared background check with `Scripts/duet-background.sh enable`.

## Model handoffs

[Client setup](docs/handoffs.md#모든-로컬-프로젝트에서-사용하기) · [Handoff skill](.agents/skills/assistant-dashboard/SKILL.md)

Codex, Claude Code and Gemini via Antigravity appear only while working. Keep Moa running. Confirm the exact task and recipients once in the calling client's MCP form. Clients without form support cannot submit jobs. Separate tool requests during execution have one-time allow and decline controls in Moa.

Automatic routing checks task-specific scores and subscription allowances. Use the same ID for status, usage and result queries. Moa no longer monitors unrelated project chats. Previous records and settings remain in `.codex/work/DashboardData/`. Keep this local data private.

## Project history

The following Korean documents describe earlier milestones, including the former chat workspace and account screens.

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
