import Clocks
import Foundation
import StudyCore
import Testing

@testable import StudySignals

@Suite("Collector")
struct CollectorTests {
    @Test("typical poll records frontmost app and title when Accessibility granted")
    func typicalPoll() async throws {
        let store = FakeEventStore()
        let titles = FakeWindowTitleBox()
        titles.titlesByPID[42] = "Lecture notes"
        let time = FixedTimeSource(Date(unixSeconds: 1_000))
        let collector = Collector(
            frontmost: FakeFrontmost(
                info: FrontmostAppInfo(appName: "Notes", bundleID: "com.apple.Notes", processID: 42)
            ),
            windowTitles: titles,
            idleTime: FakeIdle(seconds: 5),
            permissions: FakePermissions(statuses: [.accessibility: .granted]),
            events: store,
            timeSource: time,
            clock: ImmediateClock()
        )

        let event = try await collector.pollOnce(sessionID: 7)
        #expect(event?.appName == "Notes")
        #expect(event?.windowTitle == "Lecture notes")
        #expect(event?.phase == .focus)
        #expect(await store.observationCount() == 1)
        #expect(titles.callCount == 1)
    }

    @Test("without Accessibility, title is nil and window API is not called")
    func noAccessibilitySkipsTitle() async throws {
        let store = FakeEventStore()
        let titles = FakeWindowTitleBox()
        titles.titlesByPID[1] = "secret"
        let collector = Collector(
            frontmost: FakeFrontmost(
                info: FrontmostAppInfo(
                    appName: "Safari", bundleID: "com.apple.Safari", processID: 1)
            ),
            windowTitles: titles,
            idleTime: FakeIdle(seconds: 0),
            permissions: FakePermissions(statuses: [.accessibility: .notDetermined]),
            events: store,
            timeSource: FixedTimeSource(Date(unixSeconds: 50)),
            clock: ImmediateClock()
        )

        let event = try await collector.pollOnce(sessionID: 1)
        #expect(event?.windowTitle == nil)
        #expect(event?.appName == "Safari")
        #expect(titles.callCount == 0)
    }

    @Test("idle above threshold stamps phase idle")
    func idlePhase() async throws {
        let store = FakeEventStore()
        let collector = Collector(
            frontmost: FakeFrontmost(
                info: FrontmostAppInfo(appName: "Xcode", bundleID: nil, processID: 9)
            ),
            windowTitles: FakeWindowTitleBox(),
            idleTime: FakeIdle(seconds: 200),
            permissions: FakePermissions(statuses: [.accessibility: .granted]),
            events: store,
            timeSource: FixedTimeSource(Date(unixSeconds: 10)),
            clock: ImmediateClock()
        )

        _ = try await collector.pollOnce(sessionID: 1, idleThreshold: 120)
        #expect(await store.lastPhase() == .idle)
    }

    @Test("no frontmost app yields nil and does not ingest")
    func emptyFrontmost() async throws {
        let store = FakeEventStore()
        let collector = Collector(
            frontmost: FakeFrontmost(info: nil),
            windowTitles: FakeWindowTitleBox(),
            idleTime: FakeIdle(seconds: 0),
            permissions: FakePermissions(statuses: [.accessibility: .granted]),
            events: store,
            timeSource: FixedTimeSource(Date(unixSeconds: 1)),
            clock: ImmediateClock()
        )

        let event = try await collector.pollOnce(sessionID: 1)
        #expect(event == nil)
        #expect(await store.observationCount() == 0)
    }

    @Test("title redactor can replace sensitive titles")
    func redaction() async throws {
        let store = FakeEventStore()
        let titles = FakeWindowTitleBox()
        titles.titlesByPID[3] = "Bank balance"
        let collector = Collector(
            frontmost: FakeFrontmost(
                info: FrontmostAppInfo(
                    appName: "Bank",
                    bundleID: "com.example.bank",
                    processID: 3
                )
            ),
            windowTitles: titles,
            idleTime: FakeIdle(seconds: 0),
            permissions: FakePermissions(statuses: [.accessibility: .granted]),
            events: store,
            timeSource: FixedTimeSource(Date(unixSeconds: 2)),
            clock: ImmediateClock(),
            titleRedactor: { bundleID, title in
                bundleID == "com.example.bank" ? "[redacted]" : title
            }
        )

        let event = try await collector.pollOnce(sessionID: 1)
        #expect(event?.windowTitle == "[redacted]")
    }

    @Test("sleep signal closes the current event")
    func sleepClosesEvent() async throws {
        let store = FakeEventStore()
        let sleep = ControllableSleep()
        let time = FixedTimeSource(Date(unixSeconds: 9_000))
        let collector = Collector(
            frontmost: FakeFrontmost(info: nil),
            windowTitles: FakeWindowTitleBox(),
            idleTime: FakeIdle(seconds: 0),
            permissions: FakePermissions(),
            events: store,
            timeSource: time,
            clock: ImmediateClock(),
            sleepSignal: sleep
        )

        let runTask = Task {
            await collector.run(sessionID: 55, pollInterval: 60)
        }
        try await Task.sleep(for: .milliseconds(20))
        sleep.emit()
        try await Task.sleep(for: .milliseconds(50))
        #expect(await store.closed(for: 55) == time.now)
        runTask.cancel()
        sleep.finish()
        await runTask.value
    }
}

@Suite("SystemWindowTitle redaction")
struct WindowTitleRedactionTests {
    @Test("configured bundle ids become [redacted]")
    func redacts() {
        let titles = SystemWindowTitle(redactedBundleIDs: ["com.example.vault"])
        #expect(
            titles.redactedTitle(bundleID: "com.example.vault", title: "Secret") == "[redacted]"
        )
    }

    @Test("unlisted bundle keeps title")
    func keeps() {
        let titles = SystemWindowTitle(redactedBundleIDs: ["com.example.vault"])
        #expect(titles.redactedTitle(bundleID: "com.apple.Notes", title: "Notes") == "Notes")
    }

    @Test("nil title stays nil")
    func nilTitle() {
        let titles = SystemWindowTitle(redactedBundleIDs: ["com.example.vault"])
        #expect(titles.redactedTitle(bundleID: "com.example.vault", title: nil) == nil)
    }
}

@Suite("NoSleepSignal")
struct NoSleepSignalTests {
    @Test("empty stream finishes immediately")
    func finishes() async {
        var count = 0
        for await _ in NoSleepSignal().sleepEvents() {
            count += 1
        }
        #expect(count == 0)
    }
}
