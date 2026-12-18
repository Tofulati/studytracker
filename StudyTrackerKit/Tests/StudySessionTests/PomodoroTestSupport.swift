import Foundation
import StudySession

enum PomodoroTestSupport {
    static var config: Pomodoro.Config {
        Pomodoro.Config(
            focusDuration: 25,
            shortBreakDuration: 5,
            longBreakDuration: 15,
            focusesPerLongBreak: 4
        )
    }

    static var t0: Date { Date(timeIntervalSince1970: 1_700_000_000) }
}
