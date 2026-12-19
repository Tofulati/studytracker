import StudyLLM
import Testing

@Suite("OllamaClient config")
struct OllamaClientConfigTests {
    @Test("typical model name is trimmed")
    func typicalModel() {
        #expect(
            OllamaClient.modelFromEnvironment(["OLLAMA_MODEL": " llama3.2 "])
                == "llama3.2"
        )
    }

    @Test("empty environment yields empty model")
    func emptyEnvironment() {
        #expect(OllamaClient.modelFromEnvironment([:]) == "")
    }

    @Test("whitespace-only model is treated as empty")
    func whitespaceModel() {
        #expect(OllamaClient.modelFromEnvironment(["OLLAMA_MODEL": "  "]) == "")
    }

    @Test("missing key is empty even when other keys exist")
    func missingKey() {
        #expect(
            OllamaClient.modelFromEnvironment(["OLLAMA_URL": "http://localhost:11434"])
                == ""
        )
    }
}
