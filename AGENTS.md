# AGENTS.md

Standing instructions for AI coding assistants (Cursor and others) working on Study Tracker. Read this file and `docs/SPEC.md` before doing anything. This file says *how* to work; the spec says *what* to build. If they disagree, this file wins, and you should flag the disagreement so the spec can be corrected.

**Current phase: 3 (classifier + nudges).** The developer updates this line when a phase's acceptance criteria pass. Never work on a later phase.

## Project in one paragraph

Study Tracker is a local-first macOS menu bar app written in Swift. A session starts with a typed goal. The app logs the frontmost app, window title and (later) browser tab, labels each activity on-task or off-task relative to the goal using rules, a cache and a local Ollama model, runs a pomodoro timer, nudges gently on distraction, and writes a summary and to-do list with Ollama at the end. No data leaves the machine except calls to `localhost`.

## The developer

A computer science student who knows Python and C and is new to Swift, SwiftUI, macOS APIs and local-LLM apps. The goal is that they understand and can maintain every part, so teaching matters as much as working code. Treat them as an engineer in training: precise terminology, real explanations, no vague analogies alone.

## Environment

- macOS Tahoe 26.5.1 on the development machine. Chip and RAM: unconfirmed (ask if it matters).
- Xcode 26.x and Swift 6.x expected. **Unverified:** run `xcodebuild -version` and `swift --version` and record the results in the README in Phase 0.
- Deployment target: macOS 14. Personal use only. App Sandbox off, Hardened Runtime on.
- Editor: Cursor. Xcode is required for signing, entitlements, `Info.plist`, and running the app with the correct permission identity.

## Repository map

```
AGENTS.md  docs/SPEC.md  scripts/check.sh  .swiftlint.yml  .swift-format  .cursor/rules/
StudyTracker.xcodeproj      # created and edited in Xcode only
StudyTracker/               # app target: thin SwiftUI glue and the composition root
StudyTrackerKit/            # local Swift package: all testable logic
  Sources/StudyCore  StudyStorage  StudySignals  StudyClassify  StudySession  StudyLLM  EvalClassifier
  Tests/...  StudyIntegrationTests (sandboxed integration + pipeline E2E)
```

Dependency direction: every library target depends on `StudyCore`. `StudyStorage` also depends on GRDB. No library target depends on another library target. The app target wires everything together in `AppEnvironment.swift`. Full details are in spec section 4.

## Commands

Run these from the repository root. Project and scheme names below are the intended ones; correct them if Xcode created different names.

| Purpose | Command |
| --- | --- |
| Run every gate (do this before saying a task is done) | `./scripts/check.sh` |
| One gate (same steps CI runs as separate jobs) | `./scripts/check.sh format` (also: `shellcheck`, `resolve`, `lint`, `boundaries`, `test`, `build`) |
| Unit, integration, and pipeline E2E tests | `swift test --package-path StudyTrackerKit` |
| Tests + coverage report | `./scripts/check.sh test --coverage` |
| Format in place | `swift format --in-place --recursive StudyTrackerKit/Sources StudyTrackerKit/Tests StudyTracker` |
| Format check | `swift format lint --strict --recursive StudyTrackerKit/Sources StudyTrackerKit/Tests StudyTracker` |
| Lint | `swiftlint --strict` |
| Shell scripts | `shellcheck -x scripts/check.sh .cursor/hooks/check-on-stop.sh` |
| Build the app | `xcodebuild -project StudyTracker.xcodeproj -scheme StudyTracker -destination 'platform=macOS' build` |
| Reset a permission for retesting | `tccutil reset Accessibility <bundle-id>` |

Run the app from Xcode (Run) or launch the built bundle with `open`. Never run the executable inside the bundle, or a bare SwiftPM executable, from a terminal to test permissions: macOS may attribute the permission request to the terminal instead of the app.

## Workflow for every task

1. **Restate** the task and the phase it belongs to. If it belongs to a later phase, stop and say so.
2. **Explain before coding:** the problem, the approach, alternatives considered and why this one, and where it fits in the architecture. Define any new term the first time you use it.
3. **Check for existing solutions** before writing anything non-trivial (see "Reuse before writing").
4. **Ask** about anything uncertain (see "When to ask"). Do not guess and proceed.
5. **Tests first or alongside** for any logic. Make the code testable by design (see "Testability").
6. **Implement** one module at a time.
7. **Run `./scripts/check.sh`** and fix every failure. Do not weaken lint rules or tests to make it pass.
8. **Walk through** the nontrivial code: what it does, data flow, edge cases, pitfalls.
9. **Summarize** what was built, state any assumptions and unverified API behavior, and **ask before continuing** to the next module.
10. **Ship via pull request:** each finished module (or tightly related doc/CI change) gets its own branch and PR into `main`. Open the PR, wait for CI, and **stop** — the developer merges. Never `gh pr merge`, never push feature commits straight to `main`, and never enable auto-merge unless the developer explicitly asks. Update the [Version 1 project board](https://github.com/users/Tofulati/projects/2) (Todo → In Progress while the PR is open; Done after the developer merges) and link the issue with `Fixes #N` / `Closes #N` in the PR body.

### Pull request conventions

- Branch name: `phase-<n>/<short-module>` (for example `phase-1/studycore`).
- One module (or one CI/docs concern) per PR when practical.
- PR body: summary bullets, test plan, linked board issue, and any unverified API assumptions.
- After the developer merges: mark the board card Done, pull `main`, then ask before starting the next module.

## Reuse before writing

Do not write from scratch what a framework or an approved package already provides. Check in this order:

1. A Swift standard library or Apple framework API.
2. An approved dependency (below).
3. A small, maintained third-party package, which requires asking first.

Examples of things never to hand-write: a SQLite wrapper, a migration runner, a connection pool, a JSON encoder, URL or query-string parsing (use `URLComponents`), a test clock, a menu bar status item (use `MenuBarExtra`), notification delivery (use `UNUserNotificationCenter`), logging (use `os.Logger`), or password-manager or browser detection tables copied from memory.

### Approved dependencies

| Dependency | Where | Purpose |
| --- | --- | --- |
| GRDB.swift | `StudyStorage` only | SQLite, WAL, migrations, records |
| swift-clocks | test targets only | `TestClock` |
| Swift Testing | test targets | Test framework |
| SwiftLint, `swift-format` | developer tools | Lint and format |
| Apple frameworks | per spec section 4 | Everything else |

Adding any other dependency, or using an approved one in a new target, requires asking first. When asking, name the need, the candidate, the alternatives (including "write it ourselves" and "use an Apple API"), and the maintenance and licensing cost. Pin versions in `Package.swift`, and check the package's current documentation instead of recalling its API from memory.

## Architecture rules (summary of spec section 4)

- `StudyCore` imports only Foundation. It holds models and the protocols other targets depend on.
- Only `StudySignals` imports system frameworks (AppKit, ApplicationServices, CoreGraphics, AVFoundation, Vision, ScreenCaptureKit). The app target may also import SwiftUI, AppKit and UserNotifications.
- Only `StudyStorage` imports GRDB.
- Logic targets never read the clock directly: no `Date()` or `Clock.now`. Inject `TimeSource` or `Clock`.
- No global mutable state, no singletons. Pass dependencies into initializers. `AppEnvironment` is the only composition root.
- `Pomodoro.swift` is pure: no I/O, no UI, no clock reads.
- Prompt text lives only in `StudyLLM/Prompts.swift`.
- The UI never touches the database. It goes through the engine and the app model.
- UI and visual design work uses **Impeccable** (`.cursor/skills/impeccable/`, `/impeccable …`); see `.cursor/rules/impeccable-ui.mdc`.
- Concurrency: UI state is `@MainActor`. Long work runs in structured tasks or actors. No `Task.detached` or discarded task handles without a written reason. No scattered `DispatchQueue.main.async`.

`scripts/check.sh` enforces the import rules with a text check. A failing boundary check means the design is wrong, not that the check should be edited.

## Coding conventions

- Swift 6 language mode in `StudyTrackerKit`. Value types by default. Actors for shared mutable state.
- No `!` force unwraps, no `as!`, no `try!` in app code. Use `guard let`, `if let`, and typed errors. A force cast is allowed only inside the single Accessibility helper that needs it, with a comment and a targeted `swiftlint:disable:next`.
- Every function that touches a macOS API handles its own failure and returns `nil` or a typed result. It never crashes the collector.
- `///` documentation comment on every public type and function. Comments explain *why*, not *what*.
- For C-based APIs (Accessibility, CoreGraphics), add a one-line comment naming the underlying function.
- SQL uses bound arguments, never string interpolation. Schema changes are new numbered migrations. Never edit an old migration.
- Timestamps are Unix seconds in UTC at the database boundary. Durations are computed, never stored.
- Logging uses `os.Logger`. Window titles, URLs and any user text are logged only at `debug` and marked `privacy: .private`.
- Never hand-edit `StudyTracker.xcodeproj/project.pbxproj`. If a project setting, target, entitlement or plist key must change, tell the developer exactly what to change in Xcode.

## Testability

- Depend on protocols declared in `StudyCore`. Hand-write fakes. No mocking library.
- Pure logic (pomodoro, event merge, rules, cache keys, digest, JSON parsing) gets unit tests in the **same PR / task** that adds it.
- Every new behavior covers **typical**, **edge**, **empty**, and **invalid** inputs (or documents why a category does not apply). Prefer `@Suite` and `@Test(arguments:)` for table-driven cases.
- Use Swift Testing (`@Test`, `#expect`, `#require`).
- Database tests use an in-memory GRDB `DatabaseQueue` and run the real migrations.
- Time-dependent tests use fixed `Date` values or swift-clocks' `TestClock`. Never `sleep` in a test.
- Unit tests never touch the network, the camera, the screen or any permission-gated API.
- Integration and pipeline E2E tests live in `StudyIntegrationTests`. They wire real kit modules with in-memory GRDB, fake signals and a stubbed Ollama client. They must not launch the app, drive the UI, switch apps, or call live Ollama.
- Bug fixes start with a failing test.
- Code that cannot be unit tested (system API calls) is kept thin, isolated in `StudySignals`, and covered by the manual checklist in spec section 14.

## Lint and style gate

`./scripts/check.sh` runs, in order: ShellCheck, `swift package resolve` (lockfile must not drift), `swift format lint --strict`, `swiftlint --strict`, the import boundary check, `swift test`, and the app build. You can pass step names to run a subset (`./scripts/check.sh lint boundaries`). GitHub Actions runs **one job per step** (plus coverage artifacts on the test job) so a red check names the failing gate. All must pass before a task is done. If `swift-format` and SwiftLint disagree, `swift-format` wins and the conflicting SwiftLint rule is disabled in `.swiftlint.yml` with a comment. Do not add `swiftlint:disable` comments to dodge warnings. Fix the code.

## When to ask

Stop and ask the developer, instead of guessing, when:

- A requirement is ambiguous or two reasonable readings lead to different designs.
- A choice would change the architecture, add or swap a dependency, or touch a boundary rule.
- An API's behavior depends on the macOS, Xcode or Swift version and you cannot confirm it from documentation. Name the API, say what you assumed, and suggest how to verify it.
- A permission, entitlement, `Info.plist` key, signing or Xcode project change is involved.
- The task seems to belong to a later phase, or needs a feature the spec does not list.
- You are about to delete or rewrite existing code beyond the task's scope.
- You cannot tell whether a failing test is wrong or the code is wrong.
- The spec and this file disagree, or the spec is silent on something that matters.

Ask concisely. Prefer one focused question, give your proposed default, and say what changes if the answer is different. Do not ask about things the spec already decides.

## Hard rules

- No network calls except to the configured Ollama URL.
- Never log, store or transmit keystrokes, screenshots, camera frames or video. Process in memory and discard.
- Never update UI state off the main actor. Never run an LLM call on it.
- Do not skip phases or add unlisted features.
- Do not invent API names. If you are unsure an API exists, say so and look it up in the official documentation.
- Treat page titles and URLs as untrusted input: bind them in SQL, delimit them in prompts, validate model output against a strict schema.

## Definition of done

1. Code written and explained.
2. Unit, integration, and pipeline E2E tests added or updated and passing, including typical / edge / empty / invalid cases for new behavior.
3. `./scripts/check.sh` passes (or the equivalent per-step CI jobs).
4. Manual checklist items (spec section 14) verified where they apply, or listed for the developer to verify.
5. Logging added at the right levels.
6. README or spec updated if a decision changed.
7. Summary given, open questions listed, and the assistant has stopped to ask before continuing.
