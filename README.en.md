# AI Assistant Dashboard

[한국어](README.md) · English

Review existing Claude Code sessions, assign a task to Codex and check quota and results in one macOS app.

**Development build** · [Validation notes in Korean](docs/demo-validation.md) · [Milestones](docs/mvp-plan.md)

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
- Use **Choose folder** to observe Claude Code sessions. Open **Sample project** to use the bundled `Examples` folder. Existing sessions are read only.
- Choose **New task**, Codex and **Sample notes**. For your own attachment, pick a UTF-8 text or Markdown file up to 64 KB inside the connected folder. Preview the exact message. **Review settings** opens a single desktop Codex session. **Assign** sends a real request using your subscription.
- Read the response and check **Usage**. Shortcuts include `⌘N`, `⌘F` and `⌘R` for writing, finding and refreshing.

The app uses the Codex executable bundled with the desktop app and requires ChatGPT sign-in. Real approval and cancellation paths still need validation. Gemini quota is read only through Antigravity. Muse, Duet and Dots support manual copying, marking a request as sent and pasting the result.

Local SQLite data lives under `.codex/work/DashboardData/`. The app retains external session metadata for 30 days. Turn off observation or clear external history under **Connections**. Requests and results saved through the app can be deleted separately. Keep this unencrypted database private.

The companion skill, automatic assignment and weekly scheduling are planned. Repository publication awaits a full desktop run with removable volume access.

## Project documents

The detailed documents are in Korean.

- [Product requirements v0.6 and 13 acceptance criteria](docs/requirements.md)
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
