import Foundation
import StudyClassify
import StudyCore
import StudyLLM

/// Phase 3 evaluation harness: rules plus the configured local Ollama model.
@main
enum EvalClassifierMain {
    static func main() async {
        let model = OllamaClient.modelFromEnvironment()
        guard !model.isEmpty else {
            fputs("OLLAMA_MODEL is unset. Export a local model name and retry.\n", stderr)
            Foundation.exit(1)
        }

        let fixtureURL: URL
        do {
            fixtureURL = try resolveFixtureURL()
        } catch {
            fputs("Could not find classification_cases.json.\n", stderr)
            Foundation.exit(1)
        }

        let cases: [ClassificationCase]
        do {
            cases = try FixtureLoader.load(from: fixtureURL)
        } catch {
            fputs("Fixture error: \(error)\n", stderr)
            Foundation.exit(1)
        }

        let client = OllamaClient(baseURL: OllamaClient.baseURLFromEnvironment())
        guard await client.isAvailable() else {
            fputs("Ollama is not reachable at the configured localhost URL.\n", stderr)
            Foundation.exit(1)
        }

        let classifier = ClassifierEvaluation.liveClassifier(
            model: model,
            baseURL: OllamaClient.baseURLFromEnvironment()
        )
        let rows = await ClassifierEvaluation.run(cases: cases, classifier: classifier)
        print(ClassifierEvaluation.report(model: model, rows: rows))
    }

    /// Resolves the fixture from argv, the repo layout, or the current directory.
    static func resolveFixtureURL() throws -> URL {
        if CommandLine.arguments.count > 1 {
            return URL(fileURLWithPath: CommandLine.arguments[1])
        }
        let relative = "StudyTrackerKit/Tests/Fixtures/classification_cases.json"
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        var dir = cwd
        for _ in 0..<6 {
            let candidate = dir.appendingPathComponent(relative)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            dir.deleteLastPathComponent()
        }
        throw FixtureError.unreadable
    }
}
