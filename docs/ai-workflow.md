# AI workflow

Raindrop is built with Claude Code as the main implementer, working from a scoped plan with a human reviewing direction and results.

- The plan is split into small steps, each with a check that can be run without a person: unit tests for the core, golden journeys for the data, and simulator runs for the app.
- Pure logic lives in a package that tests in milliseconds, so most changes are verified before the app is built.
- The agent builds, launches and drives the app in the iOS Simulator to confirm each visible change.
- What only a person or a physical device can judge (feel on a real phone, store submission) is collected and done last.
- Decisions that shape the project are recorded as ADRs in `docs/adr/`.
- Things that move are checked from screen recordings cut into frames, since a single screenshot cannot show an animation.
- Numbers are measured before they are trusted: tap accuracy, launch and load times and memory each got a small debug switch or log so the measurement can be repeated, and the results are written into the docs with how they were taken.
- Anything that could not be checked without a person or a device is said plainly in the docs, not passed over.
- Planning notes, hand-offs between sessions and the list of open questions are kept outside the repository; what is public from them is written into these docs.
