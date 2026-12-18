import Foundation
import StudySession
import Testing

@Suite("Pomodoro typical")
struct PomodoroTypicalTests {
    private var config: Pomodoro.Config { PomodoroTestSupport.config }
    private var t0: Date { PomodoroTestSupport.t0 }

    @Test("typical start enters focus with endsAt = now + focusDuration")
    func typicalStart() {
        var pomodoro = Pomodoro(config: config)
        let effects = pomodoro.start(now: t0)
        #expect(pomodoro.state == .focus(endsAt: t0.addingTimeInterval(25)))
        #expect(
            effects == [
                .phaseChanged(from: .idle, to: .focus(endsAt: t0.addingTimeInterval(25)))
            ]
        )
        #expect(pomodoro.remaining(at: t0) == 25)
    }

    @Test("typical cycle: focus → short break → focus")
    func typicalFocusShortBreakFocus() {
        var pomodoro = Pomodoro(config: config)
        _ = pomodoro.start(now: t0)

        let afterFocus = t0.addingTimeInterval(25)
        let focusEffects = pomodoro.tick(now: afterFocus)
        #expect(pomodoro.cyclesDone == 1)
        #expect(
            pomodoro.state == .shortBreak(endsAt: afterFocus.addingTimeInterval(5))
        )
        #expect(focusEffects.contains(.focusCompleted(cyclesDone: 1)))
        #expect(
            focusEffects.contains(
                .phaseChanged(
                    from: .focus(endsAt: afterFocus),
                    to: .shortBreak(endsAt: afterFocus.addingTimeInterval(5))
                )
            )
        )

        let afterBreak = afterFocus.addingTimeInterval(5)
        _ = pomodoro.tick(now: afterBreak)
        #expect(pomodoro.state == .focus(endsAt: afterBreak.addingTimeInterval(25)))
        #expect(pomodoro.cyclesDone == 1)
    }

    @Test("every fourth completed focus goes to long break")
    func fourthFocusLongBreak() {
        var pomodoro = Pomodoro(config: config)
        _ = pomodoro.start(now: t0)

        var now = t0
        for cycle in 1...3 {
            now = now.addingTimeInterval(25)
            _ = pomodoro.tick(now: now)
            #expect(pomodoro.cyclesDone == cycle)
            guard case .shortBreak = pomodoro.state else {
                Issue.record("expected short break after focus \(cycle)")
                return
            }
            now = now.addingTimeInterval(5)
            _ = pomodoro.tick(now: now)
        }

        now = now.addingTimeInterval(25)
        let effects = pomodoro.tick(now: now)
        #expect(pomodoro.cyclesDone == 4)
        #expect(pomodoro.state == .longBreak(endsAt: now.addingTimeInterval(15)))
        #expect(effects.contains(.focusCompleted(cyclesDone: 4)))
    }

    @Test("pause freezes remaining; resume continues from it")
    func pauseResumePreservesRemaining() {
        var pomodoro = Pomodoro(config: config)
        _ = pomodoro.start(now: t0)

        let mid = t0.addingTimeInterval(10)
        _ = pomodoro.pause(now: mid)
        #expect(pomodoro.state == .paused(from: .focus, remaining: 15))
        #expect(pomodoro.remaining(at: mid) == 15)

        let later = mid.addingTimeInterval(100)
        _ = pomodoro.resume(now: later)
        #expect(pomodoro.state == .focus(endsAt: later.addingTimeInterval(15)))
        #expect(pomodoro.remaining(at: later) == 15)
    }
}

@Suite("Pomodoro edge")
struct PomodoroEdgeTests {
    private var config: Pomodoro.Config { PomodoroTestSupport.config }
    private var t0: Date { PomodoroTestSupport.t0 }

    @Test("tick far in the future advances only one phase")
    func tickFarFutureOnePhase() {
        var pomodoro = Pomodoro(config: config)
        _ = pomodoro.start(now: t0)

        let twoHoursLater = t0.addingTimeInterval(2 * 60 * 60)
        let effects = pomodoro.tick(now: twoHoursLater)
        #expect(pomodoro.cyclesDone == 1)
        #expect(
            pomodoro.state == .shortBreak(endsAt: twoHoursLater.addingTimeInterval(5))
        )
        #expect(effects.filter { if case .phaseChanged = $0 { true } else { false } }.count == 1)

        let evenLater = twoHoursLater.addingTimeInterval(2 * 60 * 60)
        _ = pomodoro.tick(now: evenLater)
        #expect(pomodoro.cyclesDone == 1)
        #expect(pomodoro.state == .focus(endsAt: evenLater.addingTimeInterval(25)))
    }

    @Test("tick exactly at endsAt transitions")
    func tickAtExactEndsAt() {
        var pomodoro = Pomodoro(config: config)
        _ = pomodoro.start(now: t0)
        let ends = t0.addingTimeInterval(25)
        _ = pomodoro.tick(now: ends)
        #expect(pomodoro.cyclesDone == 1)
        guard case .shortBreak = pomodoro.state else {
            Issue.record("expected short break")
            return
        }
    }

    @Test("skip from focus counts as focus completed")
    func skipFocusCompletesCycle() {
        var pomodoro = Pomodoro(config: config)
        _ = pomodoro.start(now: t0)
        let effects = pomodoro.skip(now: t0.addingTimeInterval(1))
        #expect(pomodoro.cyclesDone == 1)
        #expect(effects.contains(.focusCompleted(cyclesDone: 1)))
        guard case .shortBreak = pomodoro.state else {
            Issue.record("expected short break after skip")
            return
        }
    }

    @Test("skip from break begins focus without incrementing cycles")
    func skipBreakStartsFocus() {
        var pomodoro = Pomodoro(config: config)
        _ = pomodoro.start(now: t0)
        _ = pomodoro.tick(now: t0.addingTimeInterval(25))
        #expect(pomodoro.cyclesDone == 1)
        let now = t0.addingTimeInterval(26)
        _ = pomodoro.skip(now: now)
        #expect(pomodoro.cyclesDone == 1)
        #expect(pomodoro.state == .focus(endsAt: now.addingTimeInterval(25)))
    }

    @Test("end from every non-idle state returns to idle and clears cycles")
    func endFromEveryState() {
        let cases: [(String, (inout Pomodoro, Date) -> Void)] = [
            ("focus", { pomodoro, now in _ = pomodoro.start(now: now) }),
            (
                "shortBreak",
                { pomodoro, now in
                    _ = pomodoro.start(now: now)
                    _ = pomodoro.tick(now: now.addingTimeInterval(25))
                }
            ),
            (
                "longBreak",
                { pomodoro, now in
                    _ = pomodoro.start(now: now)
                    var clock = now
                    for _ in 1...4 {
                        clock = clock.addingTimeInterval(25)
                        _ = pomodoro.tick(now: clock)
                        if case .shortBreak = pomodoro.state {
                            clock = clock.addingTimeInterval(5)
                            _ = pomodoro.tick(now: clock)
                        }
                    }
                }
            ),
            (
                "paused",
                { pomodoro, now in
                    _ = pomodoro.start(now: now)
                    _ = pomodoro.pause(now: now.addingTimeInterval(1))
                }
            ),
        ]

        for (name, setup) in cases {
            var pomodoro = Pomodoro(config: config)
            setup(&pomodoro, t0)
            #expect(pomodoro.state != .idle, "precondition \(name)")
            let effects = pomodoro.end()
            #expect(pomodoro.state == .idle, "after end from \(name)")
            #expect(pomodoro.cyclesDone == 0, "cycles cleared from \(name)")
            #expect(effects.contains(.sessionEnded), "sessionEnded from \(name)")
        }
    }

    @Test("two hours of due ticks yields exact completed focus count")
    func twoHoursExactCycleCount() {
        // Per 4 focuses: 4×25 focus + 3×5 short + 1×15 long = 130s → 32.5s / focus.
        // 7200 / 32.5 = 221.538… so 221 focuses complete before the next endsAt
        // would land past the horizon.
        var pomodoro = Pomodoro(config: config)
        _ = pomodoro.start(now: t0)

        let horizon = t0.addingTimeInterval(2 * 60 * 60)
        var now = t0
        var ticks = 0
        while now < horizon {
            switch pomodoro.state {
            case .focus(let endsAt), .shortBreak(let endsAt), .longBreak(let endsAt):
                now = endsAt
                if now > horizon { break }
                _ = pomodoro.tick(now: now)
                ticks += 1
            case .idle, .paused:
                Issue.record("unexpected idle/paused during simulation")
                return
            }
        }

        #expect(pomodoro.cyclesDone == 221)
        #expect(ticks == 442)  // each focus + each break is one tick
        #expect(pomodoro.state != .idle)
    }
}

@Suite("Pomodoro empty and invalid")
struct PomodoroEmptyInvalidTests {
    private var config: Pomodoro.Config { PomodoroTestSupport.config }
    private var t0: Date { PomodoroTestSupport.t0 }

    @Test("empty: tick / pause / resume / skip / end are no-ops while idle")
    func idleNoOps() {
        var pomodoro = Pomodoro(config: config)
        #expect(pomodoro.tick(now: t0).isEmpty)
        #expect(pomodoro.pause(now: t0).isEmpty)
        #expect(pomodoro.resume(now: t0).isEmpty)
        #expect(pomodoro.skip(now: t0).isEmpty)
        #expect(pomodoro.end().isEmpty)
        #expect(pomodoro.remaining(at: t0) == nil)
    }

    @Test("start while already running is a no-op")
    func startWhileRunningNoOp() {
        var pomodoro = Pomodoro(config: config)
        _ = pomodoro.start(now: t0)
        let before = pomodoro
        #expect(pomodoro.start(now: t0.addingTimeInterval(1)).isEmpty)
        #expect(pomodoro == before)
    }

    @Test("invalid: resume when not paused is a no-op")
    func resumeWhenNotPaused() {
        var pomodoro = Pomodoro(config: config)
        _ = pomodoro.start(now: t0)
        #expect(pomodoro.resume(now: t0).isEmpty)
    }

    @Test("invalid: double pause is a no-op")
    func doublePauseNoOp() {
        var pomodoro = Pomodoro(config: config)
        _ = pomodoro.start(now: t0)
        _ = pomodoro.pause(now: t0.addingTimeInterval(5))
        let before = pomodoro
        #expect(pomodoro.pause(now: t0.addingTimeInterval(6)).isEmpty)
        #expect(pomodoro == before)
    }

    @Test("invalid: tick before endsAt does not advance")
    func tickBeforeEndsAt() {
        var pomodoro = Pomodoro(config: config)
        _ = pomodoro.start(now: t0)
        #expect(pomodoro.tick(now: t0.addingTimeInterval(24)).isEmpty)
        #expect(pomodoro.cyclesDone == 0)
        guard case .focus = pomodoro.state else {
            Issue.record("still focusing")
            return
        }
    }

    @Test("focusesPerLongBreak below 1 is treated as 1 (always long break)")
    func focusesPerLongBreakClamped() {
        var pomodoro = Pomodoro(
            config: Pomodoro.Config(
                focusDuration: 10,
                shortBreakDuration: 2,
                longBreakDuration: 9,
                focusesPerLongBreak: 0
            )
        )
        _ = pomodoro.start(now: t0)
        _ = pomodoro.tick(now: t0.addingTimeInterval(10))
        #expect(pomodoro.cyclesDone == 1)
        #expect(pomodoro.state == .longBreak(endsAt: t0.addingTimeInterval(10 + 9)))
    }

    @Test("pause at or past endsAt stores remaining 0")
    func pauseWithZeroRemaining() {
        var pomodoro = Pomodoro(config: config)
        _ = pomodoro.start(now: t0)
        _ = pomodoro.pause(now: t0.addingTimeInterval(25))
        #expect(pomodoro.state == .paused(from: .focus, remaining: 0))
    }

    @Test("skip while paused from focus completes the focus")
    func skipWhilePausedFocus() {
        var pomodoro = Pomodoro(config: config)
        _ = pomodoro.start(now: t0)
        _ = pomodoro.pause(now: t0.addingTimeInterval(5))
        let now = t0.addingTimeInterval(50)
        _ = pomodoro.skip(now: now)
        #expect(pomodoro.cyclesDone == 1)
        #expect(pomodoro.state == .shortBreak(endsAt: now.addingTimeInterval(5)))
    }
}
