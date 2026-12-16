# AI Assistant Dashboard

[한국어](README.md) · English

A planned macOS app for assigning work to AI assistants, following tasks already running in a terminal, and checking usage across subscriptions.

**Design stage.** There is no runnable app or installer yet. We plan to publish the full source for the app and its companion skill after the first verified demo.

## What should happen when you delegate work?

Suppose you ask an agent to have Gemini research a change and Codex implement it. You should be able to see who received each file, which tasks are waiting for approval, and how much usage each step incurred. You can pick the assistants yourself or let an agent delegate through a local skill within the permissions you set.

We plan to verify submission, result retrieval, scheduling, and cancellation separately for Meta Muse, Claude Duet, and ChatGPT Dots.

## First demo goals

| Scenario | What we need to verify |
|---|---|
| Claude Code has already asked Codex to review a change | Opening the app shows where the review started without starting another run. |
| You assign a new task from the app | One assistant returns a result using the existing desktop settings. Gemini runs only through Antigravity. |
| You reopen the app | Both tasks are restored once. No request is sent again. |
| You check usage | Viewing status and remaining allowances triggers zero extra model calls. Unknown limits stay unknown. |

Assignment suggestions should run locally without invoking another model. Automatic retries default to zero. A run reported by both the skill and the terminal should count only once.

## Project documents

The detailed documents are in Korean.

- [Product requirements and validation plan](docs/requirements.md)
- [Code reuse and implementation choices for OFFICESTRA and Codealong](docs/source-reuse.md)
- [Comparison of 18 products](docs/market-landscape.md)
- [Implementation notes on Orca, Oh My OpenAgent, Conductor, and CodexBar](docs/research.md)
- [Design proposal 0001 on counting a run only once](docs/decisions/0001-execution-tracking.md)
- [Contribution guide](CONTRIBUTING.md)

For feedback, describe the workflow with fictional data. Keep credentials, real conversations, session logs, and personal paths out of issues and pull requests.

## License

The project uses the [Apache License 2.0](LICENSE). We plan to offer the app free for personal use. Connected AI services set their own fees and limits.
