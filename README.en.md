# AI Assistant Dashboard

[한국어](README.md) · English

Review Claude Code sessions across projects, assign tasks to Claude Code, Codex and Gemini and check results and quota in one macOS app.

**[Four handoff routes verified](docs/handoffs.md)** · [Validation notes in Korean](docs/demo-validation.md) · [Milestones](docs/mvp-plan.md)

## Build and run

Use macOS 14 or later with Apple developer tools and Swift 5.9 or later. Run these commands at the repository root.

```sh
Scripts/native.sh check --legacy-driver
Scripts/native.sh build --legacy-driver
open ".codex/work/AI Assistant Dashboard.app"
```

On the tested Apple Silicon Mac, the default driver stopped before compilation with Swift 6.4.4. The compatibility flag worked there. Omit `--legacy-driver` on a working default toolchain. Keep the ad hoc signed app in its build folder. macOS may ask for permission to access a removable volume.

## Try it

- **Preview** shows sample tasks with light and dark appearances without connecting an account.
- Start in **General** with `⌘N`. A new task from **All tasks** defaults to General, which uses `.codex/work/General/`.
- Add multiple folders with **Projects +** or `⌘O`. The app observes existing Claude Code sessions in those folders in read-only mode. **All tasks** combines connected projects. Select a folder to filter the list. The app remembers your selection. Each project keeps separate drafts and attachments until you quit.
- Open **Manage projects** and choose **Sample project**, or select `Examples` in the sidebar if already connected.
- Choose **New task**, Codex and **Sample notes**. For your own attachment, pick a UTF-8 text or Markdown file up to 64 KB inside the connected folder. Preview the exact message. **Review settings** opens a single desktop Codex session. **Assign** sends a real request using your subscription.
- Read the response and check **Usage**. Shortcuts include `⌘N`, `⌘F` and `⌘R` for writing, finding and refreshing.

The app uses the Codex executable bundled with the desktop app and requires ChatGPT sign-in. Real approval and cancellation paths still need validation. Claude Code uses its signed-in CLI. Gemini execution and quota checks go through Antigravity only. Muse, Duet and Dots support manual copying, marking a request as sent and pasting the result.

Local SQLite data lives under `.codex/work/DashboardData/`. The app retains external session metadata for 30 days. Turn off observation or clear external history per folder under **Manage projects**. Requests and results saved through the app can be deleted separately. Keep this unencrypted database private.

[The project skill](.agents/skills/assistant-dashboard/SKILL.md) lets Claude Code and Codex propose a task for each other or Gemini. Review the exact request under **Needs attention**. Retrieve the result from the original conversation. Quit the previous app before rebuilding the app and CLI together. Only one direct assignment runs at a time. There are no automatic retries.

An animated ring marks active assistants. **Assistant settings** stores names, pictures, instructions and links locally. For Muse, enter an exact Ego Lite profile name under **Assistant settings** to open that account. Leave it blank for the default browser. **Usage → Auxiliary** separates recognised Obsidian logging sessions. Recommendations use local rules. Unattended routing and weekly scheduling are planned.

**Usage** · In one matched comparison, both the app and a direct Codex request used 21,914 input tokens. Local session hooks can independently invoke other assistants. See [measurements and limitations](docs/demo-validation.md).

## Project documents

The detailed documents are in Korean.

- [Product requirements v0.8 and 17 acceptance criteria](docs/requirements.md)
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
