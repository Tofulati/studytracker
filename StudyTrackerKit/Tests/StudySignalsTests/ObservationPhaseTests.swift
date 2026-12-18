import StudyCore
import Testing

@testable import StudySignals

@Suite("ObservationPhase")
struct ObservationPhaseTests {
    @Test("typical focus when under idle threshold")
    func underThresholdIsActive() {
        #expect(
            ObservationPhase.resolve(idleSeconds: 10, idleThreshold: 120, activePhase: .focus)
                == .focus
        )
    }

    @Test("idle when idleSeconds meets threshold")
    func atThresholdIsIdle() {
        #expect(
            ObservationPhase.resolve(idleSeconds: 120, idleThreshold: 120, activePhase: .focus)
                == .idle
        )
    }

    @Test("idle when idleSeconds exceeds threshold")
    func overThresholdIsIdle() {
        #expect(
            ObservationPhase.resolve(idleSeconds: 500, idleThreshold: 120, activePhase: .break)
                == .idle
        )
    }

    @Test("zero threshold treats any idle as idle")
    func zeroThreshold() {
        #expect(
            ObservationPhase.resolve(idleSeconds: 0, idleThreshold: 0, activePhase: .focus)
                == .idle
        )
    }

    @Test("negative idle still compared numerically")
    func negativeIdle() {
        #expect(
            ObservationPhase.resolve(idleSeconds: -1, idleThreshold: 120, activePhase: .focus)
                == .focus
        )
    }
}
