# AI workflow

Raindrop is built with Claude Code as the main implementer, working from a scoped plan with a human reviewing direction and results.

- The plan is split into small steps, each with a check that can be run without a person: unit tests for the core, golden journeys for the data, and simulator runs for the app.
- Pure logic lives in a package that tests in milliseconds, so most changes are verified before the app is built.
- The agent builds, launches and drives the app in the iOS Simulator to confirm each visible change.
- What only a person or a physical device can judge (feel on a real phone, store submission) is collected and done last.
- Decisions that shape the project are recorded as ADRs in `docs/adr/`.
