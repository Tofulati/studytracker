# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Primary: a CS student (the developer) during personal study sessions on their Mac — declare a goal, stay on task, finish a focused block of work.

Secondary (later, not yet shipped): other students or individual users who want the same local-first study companion. No multi-user accounts, classrooms, or shared workspaces in version 1.

## Product Purpose

Study Tracker is a local-first macOS menu bar app that watches what you work on during a study session relative to a typed goal, runs a pomodoro timer, gently flags drift, and (in later phases) turns the session log into a summary and next-session to-do list via a local Ollama model.

Success for version 1: start and end sessions cleanly through multiple pomodoro cycles; accurate app/window activity logging; clear off-task sites flagged promptly; optional local summary/to-dos; no study data leaving the machine.

## Positioning

Classification is always relative to the goal you typed for that session — the same site can be on-task or off-task depending on the goal. Observation and gentle nudges only; the app never blocks websites or apps. Everything stays on-device except HTTP to localhost (Ollama).

## Operating Context

Used mid-study on a personal Mac: menu-bar status item and panel (`MenuBarExtra`, no Dock icon), system notifications for phase changes, Accessibility for window titles, optional later camera/OCR. Companion tools: Xcode for run/sign, local Ollama for LLM features, SQLite event log on disk. Design work targets the menu-bar panel and related small surfaces (start session, settings, later summary), not a full windowed desktop app.

Impeccable platform tag is `ios` (Apple native / HIG path: SwiftUI, SF Symbols, semantic colors). Ship target is **macOS 14+** menu bar — not iPhone/iPad.

## Capabilities and Constraints

- Activity logging (frontmost app, window title; browser tab later)
- Pomodoro focus/break/long-break with pause, skip, idle auto-pause, sleep/wake, crash recovery
- Distraction labeling (rules → cache → local LLM) and nudges (Phase 3+)
- Session summary + to-dos (Phase 4+)
- Privacy: no keystroke logging; no cloud sync/analytics; screenshots/camera frames processed in memory and discarded when those phases exist
- Personal distribution: App Sandbox off, Hardened Runtime on; not Mac App Store
- Undecided: eventual sharing beyond personal use; brand voice beyond “gentle / unobtrusive”

## Brand Commitments

Product name: **Study Tracker**. No logo, color system, or voice guide yet.

## Evidence on Hand

Product truth lives in `README.md`, `AGENTS.md`, and `docs/SPEC.md`. UI implementation today is the SwiftUI menu-bar panel under `StudyTracker/StudyTracker/`. No marketing site, testimonials, or design comps on hand.

## Product Principles

1. Goal-relative judgment — never treat an app or site as inherently “bad.”
2. Local-first privacy — study data stays on the machine.
3. Observe and nudge — never block or punish.
4. Stay out of the way — menu-bar companion during focus, not a dashboard that competes for attention.
5. Degrade, don’t die — missing permissions or a stopped LLM must not crash a study session.

## Accessibility & Inclusion

No formal standard chosen yet. Prefer system text styles and native controls where practical so Dynamic Type and macOS accessibility settings apply. Revisit when other students become real users.
