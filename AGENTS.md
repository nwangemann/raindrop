# Raindrop: agent rules

Native iOS app. Swift 6, SwiftUI, MapKit. No third-party dependencies.

## Structure

- `Raindrop/`: app target. Views only; keep them thin. New files here are picked up automatically (file-system-synchronized group); do not edit `project.pbxproj` to add sources.
- `RaindropCore/`: local Swift package. All logic that is not UI. Must not import SwiftUI, UIKit or MapKit. Every public behaviour has a Swift Testing test.
- `RaindropUITests/`: UI test target (XCTest), also a synchronized group. Finds views by accessibility identifier. Run with `./scripts/ui-test.sh`; `check.sh` only builds it.
- `Config/Info.plist`: only keys Xcode cannot generate. It lives outside `Raindrop/` on purpose, so it is not copied as a resource.
- `pipeline/`: offline data build (Python 3.9+, numpy only; `pipeline/.venv`). Code in `raindrop_pipeline/`, tests in `tests/`. Tests that need a downloaded source file skip without it. Downloads go in `pipeline/data/`, outputs in `pipeline/out/`; both are git-ignored.

## Rules

- `./scripts/check.sh` must pass before every commit.
- Swift 6 strict concurrency: no `@unchecked Sendable`, no `nonisolated(unsafe)` without a comment saying why.
- No dependency without an ADR in `docs/adr/`.
- Every view the simulator needs to find gets an `accessibilityIdentifier`. On a view that holds other identified views, put `.accessibilityElement(children: .contain)` before it; otherwise the outer identifier replaces the inner ones and the UI tests cannot find them.
- Never show an empty screen: every wait has a loading state.
- Conventional Commits. The repository is public on GitHub (`origin`, `nwangemann/raindrop`), and `docs/` is its GitHub Pages site (`docs/index.html`). Push only when the person asks; everything pushed is public.
- Process notes (plans, handoffs, reviews) live in `dev/`, which is git-ignored. Committed files never link into it.

See `.claude/skills/raindrop-dev/SKILL.md` for how to build, run and verify.
