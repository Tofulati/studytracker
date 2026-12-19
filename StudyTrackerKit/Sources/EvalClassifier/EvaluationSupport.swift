import Foundation
import StudyClassify
import StudyCore
import StudyLLM

/// Empty rule table so `Classifier` still applies `Rules.defaults`.
struct EmptyRuleStore: RuleStore {
    func rules(goalHash: String?) async throws -> [Rule] {
        []
    }
}

/// Cache that never hits, so evaluation measures rules plus the live model.
actor EmptyClassificationCache: ClassificationCache {
    func lookup(goalHash: String, key: String) async throws -> ClassificationCacheEntry? {
        nil
    }

    func store(_ entry: ClassificationCacheEntry) async throws {}
}

/// One evaluated fixture row.
struct EvaluationRow: Equatable, Sendable {
    var fixture: ClassificationCase
    var predicted: Label
    var source: LabelSource?
}

/// Runs the production classifier over fixture cases and prints accuracy.
enum ClassifierEvaluation: Sendable {
    /// Classifies every case. Does not write a persistent cache.
    static func run(
        cases: [ClassificationCase],
        classifier: Classifier
    ) async -> [EvaluationRow] {
        var rows: [EvaluationRow] = []
        rows.reserveCapacity(cases.count)
        for fixture in cases {
            let result = await classifier.classify(
                goal: fixture.goal,
                appName: fixture.app,
                bundleID: fixture.bundleID,
                windowTitle: fixture.title,
                url: fixture.url
            )
            rows.append(
                EvaluationRow(
                    fixture: fixture,
                    predicted: result.label,
                    source: result.source
                )
            )
        }
        return rows
    }

    /// Correct / total, treating `unknown` as a miss.
    static func accuracy(of rows: [EvaluationRow]) -> Double {
        guard !rows.isEmpty else { return 0 }
        let correct = rows.filter { $0.predicted == $0.fixture.expected }.count
        return Double(correct) / Double(rows.count)
    }

    /// Human-readable report for stdout.
    static func report(model: String, rows: [EvaluationRow]) -> String {
        let correct = rows.filter { $0.predicted == $0.fixture.expected }.count
        let percent = accuracy(of: rows) * 100
        var lines = [
            "model: \(model)",
            "cases: \(rows.count)",
            "correct: \(correct)",
            String(format: "accuracy: %.1f%%", percent),
        ]
        let misses = rows.filter { $0.predicted != $0.fixture.expected }
        if misses.isEmpty {
            lines.append("misses: none")
        } else {
            lines.append("misses:")
            for miss in misses {
                let source = miss.source?.rawValue ?? "none"
                let title = miss.fixture.title ?? ""
                let expected = miss.fixture.expected.rawValue
                let got = miss.predicted.rawValue
                lines.append(
                    "- goal=\(miss.fixture.goal) app=\(miss.fixture.app) "
                        + "title=\(title) expected=\(expected) got=\(got) source=\(source)"
                )
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Production classifier wired to localhost Ollama and an empty cache.
    static func liveClassifier(model: String, baseURL: URL) -> Classifier {
        let client = OllamaClient(baseURL: baseURL)
        return Classifier(
            ruleStore: EmptyRuleStore(),
            cache: EmptyClassificationCache(),
            llm: LLMClassifier(
                client: client,
                model: model,
                promptMessages: Prompts.classificationMessages
            ),
            timeSource: SystemTimeSource()
        )
    }
}
