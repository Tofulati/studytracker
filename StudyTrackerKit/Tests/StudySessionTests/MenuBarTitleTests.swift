import Foundation
import StudyCore
import StudySession
import Testing

@Suite("MenuBarTitle")
struct MenuBarTitleTests {
    @Test(arguments: [
        (Optional<TimeInterval>.none, "00:00"),
        (Optional(0.0), "00:00"),
        (Optional(-3.0), "00:00"),
        (Optional(59.9), "00:59"),
        (Optional(60.0), "01:00"),
        (Optional(TimeInterval(18 * 60 + 42)), "18:42"),
    ])
    func formatClock(remaining: TimeInterval?, expected: String) {
        #expect(MenuBarTitle.formatClock(remaining) == expected)
    }

    @Test func idleWhenNoSession() {
        #expect(MenuBarTitle.text(for: .idle) == "Study")
    }

    @Test func focusTitle() {
        let snapshot = SessionEngine.Snapshot(
            sessionID: 1,
            goal: "B-trees",
            pomodoroState: .focus(endsAt: Date(timeIntervalSince1970: 1_000)),
            remaining: 18 * 60 + 42,
            cyclesDone: 0,
            collectorPhase: .focus,
            pendingDecision: .none
        )
        #expect(MenuBarTitle.text(for: snapshot) == "🍅 18:42")
    }

    @Test func breakTitle() {
        let snapshot = SessionEngine.Snapshot(
            sessionID: 1,
            goal: "B-trees",
            pomodoroState: .shortBreak(endsAt: Date(timeIntervalSince1970: 1_000)),
            remaining: 3 * 60 + 10,
            cyclesDone: 1,
            collectorPhase: .break,
            pendingDecision: .none
        )
        #expect(MenuBarTitle.text(for: snapshot) == "☕ 03:10")
    }

    @Test func longBreakTitle() {
        let snapshot = SessionEngine.Snapshot(
            sessionID: 1,
            goal: "B-trees",
            pomodoroState: .longBreak(endsAt: Date(timeIntervalSince1970: 1_000)),
            remaining: 15 * 60,
            cyclesDone: 4,
            collectorPhase: .break,
            pendingDecision: .none
        )
        #expect(MenuBarTitle.text(for: snapshot) == "☕ 15:00")
    }

    @Test func pausedTitle() {
        let snapshot = SessionEngine.Snapshot(
            sessionID: 1,
            goal: "B-trees",
            pomodoroState: .paused(from: .focus, remaining: 12 * 60 + 5),
            remaining: 12 * 60 + 5,
            cyclesDone: 0,
            collectorPhase: .focus,
            pendingDecision: .none
        )
        #expect(MenuBarTitle.text(for: snapshot) == "⏸ 12:05")
    }

    @Test func emptyRemainingShowsZeroClock() {
        let snapshot = SessionEngine.Snapshot(
            sessionID: 1,
            goal: "",
            pomodoroState: .focus(endsAt: Date(timeIntervalSince1970: 1_000)),
            remaining: nil,
            cyclesDone: 0,
            collectorPhase: .focus,
            pendingDecision: .none
        )
        #expect(MenuBarTitle.text(for: snapshot) == "🍅 00:00")
    }

    @Test func invalidActiveButIdleStateFallsBack() {
        let snapshot = SessionEngine.Snapshot(
            sessionID: 1,
            goal: "x",
            pomodoroState: .idle,
            remaining: nil,
            cyclesDone: 0,
            collectorPhase: .focus,
            pendingDecision: .none
        )
        #expect(MenuBarTitle.text(for: snapshot) == "Study")
    }
}
