# Study Tracker

Study Tracker is a **local-first macOS menu bar app** for focused study sessions. You type a short goal when a session starts; the app watches which apps and windows are frontmost, decides whether that activity matches the goal, runs a pomodoro timer, nudges gently when you drift, and—at the end of the session—asks a local Ollama model for a summary and a next-session to-do list.

Everything stays on the machine. The only network traffic is HTTP to `localhost` (Ollama). There is no cloud sync, no analytics, and no keystroke or screenshot upload: later camera and OCR paths process frames in memory and discard them.

**Why a typed goal matters.** “Distracted” is meaningless without a task. YouTube during a networking lecture is off-task; the same site during a lecture that *is* on YouTube is on-task. Every classification decision is relative to the goal you declared for that session.

**Current phase: 0 (toolchain and skeleton).** Phases ahead add activity logging, pomodoro, rule/cache/LLM classification, session summaries, browser-tab awareness, optional camera attention, and optional screenshot OCR—in that order. Standing assistant rules: [`AGENTS.md`](AGENTS.md). Full build specification: [`docs/SPEC.md`](docs/SPEC.md).

### Architecture (shape of the code)

| Path | Role |
| --- | --- |
| `StudyTracker/` | Xcode app target: thin SwiftUI menu bar UI, signing, entitlements, composition root |
| `StudyTrackerKit/` | Local Swift package: all testable logic (`StudyCore`, storage, signals, classify, session, LLM, eval) |
| `scripts/check.sh` | Full gate: format, lint, import boundaries, unit tests, app build |
| `.cursor/hooks/` | Stop hook that re-runs the gate after each completed agent turn |
| `.cursor/rules/` | File-scoped Cursor rules |

Dependency direction: library targets depend on `StudyCore` only (plus GRDB in `StudyStorage`). The app target wires everything in `AppEnvironment.swift`. Logic never reads the clock directly; time is injected.

## Toolchain (recorded Phase 0)

```
ProductName:		macOS
ProductVersion:		26.5.1
BuildVersion:		25F80
```

```
Xcode 26.6
Build version 17F113
```

```
swift-driver version: 1.148.6 Apple Swift version 6.3.3 (swiftlang-6.3.3.1.3 clang-2100.1.1.101)
Target: arm64-apple-macosx26.0
```

Chip: Apple Silicon (arm64). Deployment target: macOS 14. Personal use: App Sandbox **off**, Hardened Runtime **on**. Bundle ID: set in Xcode (placeholder in docs: `com.example.StudyTracker`).

## Xcode project (Phase 0)

The macOS app project lives at:

```
StudyTracker/StudyTracker.xcodeproj
```

(SPEC’s preferred layout is `StudyTracker.xcodeproj` at the repo root; the nested path works today, and `scripts/check.sh` accepts either.)

Phase 0 skeleton: menu bar title **Study**, Accessibility trust probe, empty `AppEnvironment` / `AppModel`. Later phases fill the kit and wire it through the composition root.

**Run the app** from Xcode (**Product → Run**), or `open` the built `.app` bundle. **Do not** launch the executable inside the bundle from Terminal—macOS may attribute Accessibility (and other TCC) prompts to Terminal instead of StudyTracker.

Reset Accessibility for retesting (use your real bundle ID):

```bash
tccutil reset Accessibility com.example.StudyTracker
```

Target settings that must stay correct in Xcode (do not hand-edit `project.pbxproj`):

- Platform **macOS** (not iOS)
- **Application is agent (UIElement)** / `LSUIElement` = **YES**
- **App Sandbox** = **Off**, **Hardened Runtime** = **On**
- Local package `StudyTrackerKit` linked into the app target

## Commands

From the repository root:

```bash
./scripts/check.sh            # full gate (shellcheck, deps, format, lint, boundaries, tests, build)
./scripts/check.sh --no-build # skip xcodebuild for a faster inner loop
swift test --package-path StudyTrackerKit
```

Developer tools (Homebrew): `swiftlint`, `shellcheck`. `swift format` ships with the Xcode toolchain.

### GitHub Actions

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs `./scripts/check.sh` on every **pull request** and **push to `main`** (macOS runner). When `CI=true`, the script builds with `CODE_SIGNING_ALLOWED=NO` so the runner does not need an Apple Development Team.

[`.github/dependabot.yml`](.github/dependabot.yml) opens weekly PRs for Swift package pins under `StudyTrackerKit/` and for GitHub Actions versions.

**Xcode (one-time for CI):** the shared scheme `StudyTracker/StudyTracker.xcodeproj/xcshareddata/xcschemes/StudyTracker.xcscheme` must stay committed. In Xcode: **Product → Scheme → Manage Schemes…** → enable **Shared** for `StudyTracker` if you recreate the scheme.

### Cursor stop hook (double-check)

After each **completed** agent turn, `.cursor/hooks/check-on-stop.sh` runs `./scripts/check.sh --no-build` (format, lint, import boundaries, tests). If that fails, Cursor auto-submits a follow-up asking the agent to fix it (up to 3 loops). Success returns no follow-up. Aborted or errored turns are skipped.

The hook skips `xcodebuild` on purpose: signing needs a **Development Team** in Xcode, which the agent must not invent by editing `project.pbxproj`. Before calling a task done, still run the **full** `./scripts/check.sh` once the team is set.

Configured in [`.cursor/hooks.json`](.cursor/hooks.json). Inspect runs in Cursor’s **Hooks** output channel.
