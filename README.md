# Study Tracker

A local-first macOS menu bar app for focused study sessions. You declare a short goal when a session starts; the app observes which apps and windows are frontmost, labels each stretch of activity on-task or off-task relative to that goal, runs a pomodoro timer, nudges gently when you drift, and—when the session ends—asks a local Ollama model for a summary and a next-session to-do list.

**Why a typed goal.** “Distracted” is meaningless without a task. YouTube during a networking lecture is off-task; the same site during a lecture that *is* on YouTube is on-task. Every classification decision is relative to the goal you declared for that session.

**Privacy.** Everything stays on the machine. The only network traffic is HTTP to `localhost` (Ollama). No cloud sync, no analytics, no keystroke logging. Later camera and OCR paths process frames in memory and discard them.

Standing assistant rules: [`AGENTS.md`](AGENTS.md). Full build specification: [`docs/SPEC.md`](docs/SPEC.md).

## What it does

| Capability | Role |
| --- | --- |
| Activity logging | Frontmost app, window title, and (later) browser tab URL, merged into timed events |
| Pomodoro | Focus / break state machine surfaced in the menu bar |
| Distraction detection | Rules → cache → local LLM fallback; labels each event against the session goal |
| Session wrap-up | Compact digest of the log → Ollama → summary + next-session to-dos |
| Browser tabs (later) | Active tab title and URL from Safari / Chrome |
| Attention / OCR (later, opt-in) | Camera presence and screenshot OCR when metadata is ambiguous |

Version 1 aims for Phases 0–4 (skeleton through summaries). Later phases add richer signals without changing the core pipeline.

**Current phase: 3 (classifier + nudges).** Planning board: [Study Tracker — Version 1](https://github.com/users/Tofulati/projects/2) (one PR per module into `main`).

## Runtime architecture

Five layers; each talks only to its neighbor so collection, storage, classification, and UI can be tested and swapped independently.

```
Signal sources  →  Event log (SQLite)  →  Classifier  →  Session engine + UI
                         ↓ on session end
                    Summarizer (Ollama)
```

1. A background collector polls (~every few seconds) and emits an `Observation` (app, window title, optional URL, idle time).
2. The event log merges consecutive identical observations into one event with start and end timestamps.
3. The classifier labels new events: user rules first, then cache, then Ollama.
4. The session engine drives pomodoro state and distraction nudges; the menu bar UI consumes updates on the main actor.
5. On session end, the summarizer digests the log, calls Ollama, and stores the result.

Concurrency: UI state is `@MainActor`; long work uses structured tasks and actors. Clock time is injected (`TimeSource` / `Clock`) so logic never calls `Date()` directly. LLM calls never run on the main actor.

## Code architecture

Thin Xcode app target + one local Swift package. Library targets depend on `StudyCore` only (plus GRDB in `StudyStorage`); they do not depend on each other. The app wires everything in `AppEnvironment.swift`.

| Path | Role |
| --- | --- |
| `StudyTracker/` | App target: SwiftUI `MenuBarExtra`, signing, entitlements, composition root |
| `StudyTrackerKit/Sources/StudyCore` | Shared models and protocols (Foundation only) |
| `StudyTrackerKit/Sources/StudyStorage` | SQLite via GRDB: migrations, event merge, session rows |
| `StudyTrackerKit/Sources/StudySignals` | macOS APIs: frontmost app, Accessibility titles, idle, later camera / capture |
| `StudyTrackerKit/Sources/StudyClassify` | Rules, cache keys, LLM fallback orchestration |
| `StudyTrackerKit/Sources/StudySession` | Pure pomodoro machine + session engine |
| `StudyTrackerKit/Sources/StudyLLM` | Ollama client, prompts, digest, summarizer |
| `StudyTrackerKit/Sources/EvalClassifier` | Classifier eval executable (Phase 3) |
| `scripts/check.sh` | Format, lint, import boundaries, tests, app build |

## Development

**Toolchain (Phase 0):** macOS 26.5.1 · Xcode 26.6 · Swift 6.3.3 · arm64 · deployment target macOS 14 · App Sandbox off · Hardened Runtime on.

**Project:** `StudyTracker/StudyTracker.xcodeproj` (scheme `StudyTracker` must stay shared for CI). Run from Xcode or `open` the built `.app`; do not launch the inner binary from Terminal (TCC attribution).

**Ollama.** Classification talks to localhost only. Set `OLLAMA_URL` (default `http://localhost:11434`) and `OLLAMA_MODEL` in the Xcode scheme. There is no model name default in code; if `OLLAMA_MODEL` is unset, rule matches still label events and the LLM stage returns `unknown`.

**Classifier eval (manual).** `EvalClassifier` runs `StudyTrackerKit/Tests/Fixtures/classification_cases.json` through the real rules + Ollama path with an empty cache. It is not part of CI.

```bash
OLLAMA_MODEL=llama3.2:3b swift run --package-path StudyTrackerKit EvalClassifier
```

Baseline on this fixture with the current prompt (40 cases, 18 Dec 2026): `llama3.2:3b` 65.0% (26/40); `llama3:8b-instruct-q4_K_M` 92.5% (37/40). No acceptance threshold is set yet; retune the prompt or model only after re-running this harness.

**Logs.** Menu-bar Settings → **Debug log** mirrors recent ingest/session lines in the panel. System `os.Logger` output (including `debug` titles):

```bash
log stream --predicate 'subsystem == "tofulati.StudyTracker"' --level debug
```

```bash
./scripts/check.sh                 # full gate
./scripts/check.sh --no-build      # faster loop (skips xcodebuild)
./scripts/check.sh format lint     # one or more named steps
./scripts/check.sh test --coverage # unit, integration, pipeline E2E + llvm-cov
swift test --package-path StudyTrackerKit
```

**CI.** [`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs **separate jobs** on every PR and push to `main`: ShellCheck, package resolve, format, SwiftLint, import boundaries, tests with a downloadable coverage artifact, and the app build. The `All CI gates` job is green only when every step succeeded—use that (or the individual jobs) for branch protection. After agent turns, [`.cursor/hooks/check-on-stop.sh`](.cursor/hooks/check-on-stop.sh) re-runs `./scripts/check.sh --no-build`.

**PR tests.** Logic changes in `StudyTrackerKit` must include unit tests in the same PR covering typical, edge, empty, and invalid inputs where they apply (see `AGENTS.md` and `.cursor/rules/testing-pr-coverage.mdc`). Cross-module labeling and session wiring is covered by sandboxed `StudyIntegrationTests`; those tests never drive the desktop or call live Ollama.
