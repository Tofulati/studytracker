import StudySession
import Testing

@Suite("SessionTimingSettings")
struct SessionTimingSettingsTests {
    @Test func productionDefaultsMatchSpec() {
        let timing = SessionTimingSettings.productionDefaults
        #expect(timing.focusSeconds == 25 * 60)
        #expect(timing.breakSeconds == 5 * 60)
        #expect(timing.longBreakSeconds == 15 * 60)
        #expect(timing.idleSeconds == 120)
    }

    @Test func debugFastIsSubMinute() {
        let timing = SessionTimingSettings.debugFast
        #expect(timing.focusSeconds == 15)
        #expect(timing.breakSeconds == 5)
        #expect(timing.longBreakSeconds == 10)
        #expect(timing.idleSeconds == 8)
        #expect(timing.focusMinutesForStorage == 1)
    }

    @Test(arguments: [
        (0, 1),
        (-12, 1),
        (1, 1),
        (59, 59),
        (3 * 60 * 60, 3 * 60 * 60),
        (3 * 60 * 60 + 1, 3 * 60 * 60),
    ])
    func sanitizedClamps(raw: Int, expected: Int) {
        let timing = SessionTimingSettings(
            focusSeconds: raw,
            breakSeconds: raw,
            longBreakSeconds: raw,
            idleSeconds: raw
        ).sanitized()
        #expect(timing.focusSeconds == expected)
        #expect(timing.breakSeconds == expected)
        #expect(timing.longBreakSeconds == expected)
        #expect(timing.idleSeconds == expected)
    }

    @Test func emptyLikeZeroClampsToMinimum() {
        let timing = SessionTimingSettings(
            focusSeconds: 0, breakSeconds: 0, longBreakSeconds: 0, idleSeconds: 0
        ).sanitized()
        #expect(timing.focusSeconds == SessionTimingSettings.minimumSeconds)
    }

    @Test func storageMinutesCeilAtLeastOne() {
        let short = SessionTimingSettings(
            focusSeconds: 15, breakSeconds: 5, longBreakSeconds: 10, idleSeconds: 8
        )
        #expect(short.focusMinutesForStorage == 1)
        #expect(short.breakMinutesForStorage == 1)
        #expect(short.longBreakMinutesForStorage == 1)

        let hour = SessionTimingSettings(
            focusSeconds: 60 * 60, breakSeconds: 60, longBreakSeconds: 90, idleSeconds: 120
        )
        #expect(hour.focusMinutesForStorage == 60)
        #expect(hour.breakMinutesForStorage == 1)
        #expect(hour.longBreakMinutesForStorage == 2)
    }
}
