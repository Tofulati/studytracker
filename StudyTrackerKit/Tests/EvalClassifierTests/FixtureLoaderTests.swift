import Foundation
import StudyCore
import Testing

@testable import EvalClassifier

@Suite("FixtureLoader")
struct FixtureLoaderTests {
    @Test("typical fixture file has 30 to 50 labeled cases")
    func typicalFixtureFile() throws {
        let cases = try FixtureLoader.load(from: fixtureURL())
        #expect(cases.count >= 30)
        #expect(cases.count <= 50)
        #expect(cases.contains { $0.expected == .offTask && $0.app == "Spotify" })
        #expect(cases.contains { $0.url?.contains("reddit.com") == true })
    }

    @Test("typical JSON array decodes goal, app, title, URL, and expected label")
    func typicalDecode() throws {
        let json = """
            [{"goal":"databases exam","app":"Safari","bundle_id":"com.apple.Safari",\
            "title":"B-tree","url":"https://en.wikipedia.org/wiki/B-tree","expected":"on_task"}]
            """
        let cases = try FixtureLoader.load(from: Data(json.utf8))
        #expect(cases.count == 1)
        #expect(cases[0].goal == "databases exam")
        #expect(cases[0].expected == Label.onTask)
        #expect(cases[0].bundleID == "com.apple.Safari")
    }

    @Test("edge omitted title and URL decode as nil")
    func omittedOptionals() throws {
        let json = """
            [{"goal":"g","app":"Finder","expected":"off_task"}]
            """
        let cases = try FixtureLoader.load(from: Data(json.utf8))
        #expect(cases[0].title == nil)
        #expect(cases[0].url == nil)
        #expect(cases[0].bundleID == nil)
    }

    @Test("empty array is rejected")
    func emptySet() {
        #expect(throws: FixtureError.emptySet) {
            try FixtureLoader.load(from: Data("[]".utf8))
        }
    }

    @Test("empty goal is rejected")
    func emptyGoal() {
        let json = """
            [{"goal":"  ","app":"Safari","expected":"on_task"}]
            """
        #expect(throws: FixtureError.emptyGoal) {
            try FixtureLoader.load(from: Data(json.utf8))
        }
    }

    @Test("empty app is rejected")
    func emptyApp() {
        let json = """
            [{"goal":"g","app":"","expected":"on_task"}]
            """
        #expect(throws: FixtureError.emptyApp) {
            try FixtureLoader.load(from: Data(json.utf8))
        }
    }

    @Test("invalid unknown expected label is rejected")
    func unknownExpected() {
        let json = """
            [{"goal":"g","app":"Safari","expected":"unknown"}]
            """
        #expect(throws: FixtureError.unknownExpected) {
            try FixtureLoader.load(from: Data(json.utf8))
        }
    }

    @Test("invalid malformed JSON is rejected")
    func malformed() {
        #expect(throws: FixtureError.malformed) {
            try FixtureLoader.load(from: Data("not json".utf8))
        }
    }

    @Test("invalid missing file is unreadable")
    func missingFile() {
        let url = URL(fileURLWithPath: "/tmp/studytracker-missing-classification-cases.json")
        #expect(throws: FixtureError.unreadable) {
            try FixtureLoader.load(from: url)
        }
    }

    private func fixtureURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/classification_cases.json")
    }
}

@Suite("ClassifierEvaluation scoring")
struct ClassifierEvaluationScoringTests {
    @Test("typical accuracy counts matching labels")
    func typicalAccuracy() {
        let rows = [
            row(expected: .onTask, predicted: .onTask),
            row(expected: .offTask, predicted: .offTask),
            row(expected: .offTask, predicted: .onTask),
        ]
        #expect(ClassifierEvaluation.accuracy(of: rows) == 2.0 / 3.0)
        let report = ClassifierEvaluation.report(model: "stub", rows: rows)
        #expect(report.contains("correct: 2"))
        #expect(report.contains("expected=off_task got=on_task"))
    }

    @Test("edge unknown prediction counts as a miss")
    func unknownIsMiss() {
        let rows = [row(expected: .offTask, predicted: .unknown)]
        #expect(ClassifierEvaluation.accuracy(of: rows) == 0)
    }

    @Test("empty rows score 0")
    func emptyRows() {
        #expect(ClassifierEvaluation.accuracy(of: []) == 0)
        #expect(ClassifierEvaluation.report(model: "stub", rows: []).contains("misses: none"))
    }

    private func row(expected: Label, predicted: Label) -> EvaluationRow {
        EvaluationRow(
            fixture: ClassificationCase(
                goal: "g",
                app: "Spotify",
                bundleID: "com.spotify.client",
                title: "Spotify Premium",
                url: nil,
                expected: expected
            ),
            predicted: predicted,
            source: .llm
        )
    }
}
