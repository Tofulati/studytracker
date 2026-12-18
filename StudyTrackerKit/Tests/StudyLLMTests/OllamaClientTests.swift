import Foundation
import StudyCore
import StudyLLM
import Testing

/// One serialized suite so tests do not race on `MockURLProtocol.requestHandler`.
@Suite("OllamaClient", .serialized)
struct OllamaClientTests {
    // MARK: Typical

    @Test("chat returns assistant content")
    func chatHappyPath() async throws {
        MockURLProtocol.requestHandler = { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/api/chat")
            let body = try #require(MockHTTP.bodyData(from: request))
            let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
            #expect(object?["model"] as? String == "llama3.2")
            #expect(object?["stream"] as? Bool == false)
            #expect(object?["format"] == nil)
            return try MockHTTP.response(
                url: try #require(request.url),
                status: 200,
                json: #"{"message":{"role":"assistant","content":" hello "}}"#
            )
        }
        defer { MockURLProtocol.requestHandler = nil }

        let client = OllamaClient(session: MockHTTP.session())
        let text = try await client.chat(
            model: "llama3.2",
            messages: [ChatMessage(role: "user", content: "hi")],
            formatJSON: false,
            temperature: 0
        )
        #expect(text == "hello")
    }

    @Test("chat includes format json when requested")
    func chatJSONMode() async throws {
        MockURLProtocol.requestHandler = { request in
            let body = try #require(MockHTTP.bodyData(from: request))
            let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
            #expect(object?["format"] as? String == "json")
            return try MockHTTP.response(
                url: try #require(request.url),
                status: 200,
                json: #"{"message":{"content":"{\"ok\":true}"}}"#
            )
        }
        defer { MockURLProtocol.requestHandler = nil }

        let client = OllamaClient(session: MockHTTP.session())
        let text = try await client.chat(
            model: "m",
            messages: [ChatMessage(role: "user", content: "{}")],
            formatJSON: true,
            temperature: 0.2
        )
        #expect(text == #"{"ok":true}"#)
    }

    @Test("isAvailable true when tags returns 200")
    func healthOK() async {
        MockURLProtocol.requestHandler = { request in
            #expect(request.httpMethod == "GET")
            #expect(request.url?.path == "/api/tags")
            return try MockHTTP.response(
                url: try #require(request.url),
                status: 200,
                json: #"{"models":[{"name":"llama3.2"}]}"#
            )
        }
        defer { MockURLProtocol.requestHandler = nil }

        let client = OllamaClient(session: MockHTTP.session())
        #expect(await client.isAvailable())
    }

    // MARK: Edge

    @Test("withTimeout preserves base URL and returns new timeout")
    func withTimeoutCopy() throws {
        let baseURL = try #require(URL(string: "http://127.0.0.1:11434"))
        let base = OllamaClient(
            baseURL: baseURL,
            requestTimeout: 10,
            session: MockHTTP.session()
        )
        let long = base.withTimeout(90)
        #expect(long.requestTimeout == 90)
        #expect(base.requestTimeout == 10)
    }

    @Test("tags with empty models array still counts as available")
    func emptyModelsAvailable() async {
        MockURLProtocol.requestHandler = { request in
            try MockHTTP.response(
                url: try #require(request.url),
                status: 200,
                json: #"{"models":[]}"#
            )
        }
        defer { MockURLProtocol.requestHandler = nil }

        let client = OllamaClient(session: MockHTTP.session())
        #expect(await client.isAvailable())
    }

    @Test(arguments: [
        "http://localhost:11434",
        "http://127.0.0.1:11434",
        "http://[::1]:11434",
    ])
    func loopbackAccepted(_ raw: String) throws {
        let url = try #require(URL(string: raw))
        #expect(OllamaClient.isLoopbackURL(url))
    }

    // MARK: Empty

    @Test("empty model throws badResponse")
    func emptyModel() async {
        let client = OllamaClient(session: MockHTTP.session())
        await #expect(throws: OllamaError.badResponse) {
            try await client.chat(
                model: "",
                messages: [ChatMessage(role: "user", content: "x")],
                formatJSON: false,
                temperature: 0
            )
        }
    }

    @Test("empty messages throws badResponse")
    func emptyMessages() async {
        let client = OllamaClient(session: MockHTTP.session())
        await #expect(throws: OllamaError.badResponse) {
            try await client.chat(
                model: "m",
                messages: [],
                formatJSON: false,
                temperature: 0
            )
        }
    }

    @Test("whitespace-only assistant content throws badResponse")
    func blankContent() async {
        MockURLProtocol.requestHandler = { request in
            try MockHTTP.response(
                url: try #require(request.url),
                status: 200,
                json: #"{"message":{"content":"  \n"}}"#
            )
        }
        defer { MockURLProtocol.requestHandler = nil }

        let client = OllamaClient(session: MockHTTP.session())
        await #expect(throws: OllamaError.badResponse) {
            try await client.chat(
                model: "m",
                messages: [ChatMessage(role: "user", content: "x")],
                formatJSON: false,
                temperature: 0
            )
        }
    }

    @Test("baseURLFromEnvironment empty uses default")
    func emptyEnvURL() {
        #expect(
            OllamaClient.baseURLFromEnvironment([:]) == OllamaClient.defaultBaseURL
        )
        #expect(
            OllamaClient.baseURLFromEnvironment(["OLLAMA_URL": ""])
                == OllamaClient.defaultBaseURL
        )
    }

    // MARK: Invalid

    @Test("non-localhost base URL refuses chat")
    func remoteRefused() async throws {
        let remote = try #require(URL(string: "http://example.com:11434"))
        let client = OllamaClient(
            baseURL: remote,
            session: MockHTTP.session()
        )
        await #expect(throws: OllamaError.unavailable) {
            try await client.chat(
                model: "m",
                messages: [ChatMessage(role: "user", content: "x")],
                formatJSON: false,
                temperature: 0
            )
        }
    }

    @Test("HTTP 500 maps to badResponse")
    func httpError() async {
        MockURLProtocol.requestHandler = { request in
            try MockHTTP.response(
                url: try #require(request.url),
                status: 500,
                json: #"{"error":"boom"}"#
            )
        }
        defer { MockURLProtocol.requestHandler = nil }

        let client = OllamaClient(session: MockHTTP.session())
        await #expect(throws: OllamaError.badResponse) {
            try await client.chat(
                model: "m",
                messages: [ChatMessage(role: "user", content: "x")],
                formatJSON: false,
                temperature: 0
            )
        }
    }

    @Test("malformed JSON maps to badResponse")
    func badJSON() async {
        MockURLProtocol.requestHandler = { request in
            try MockHTTP.response(url: try #require(request.url), status: 200, json: #"not-json"#)
        }
        defer { MockURLProtocol.requestHandler = nil }

        let client = OllamaClient(session: MockHTTP.session())
        await #expect(throws: OllamaError.badResponse) {
            try await client.chat(
                model: "m",
                messages: [ChatMessage(role: "user", content: "x")],
                formatJSON: false,
                temperature: 0
            )
        }
    }

    @Test("URL timeout maps to timeout")
    func urlTimeout() async {
        MockURLProtocol.requestHandler = { _ in
            throw URLError(.timedOut)
        }
        defer { MockURLProtocol.requestHandler = nil }

        let client = OllamaClient(session: MockHTTP.session())
        await #expect(throws: OllamaError.timeout) {
            try await client.chat(
                model: "m",
                messages: [ChatMessage(role: "user", content: "x")],
                formatJSON: false,
                temperature: 0
            )
        }
    }

    @Test("connection failure maps to unavailable and isAvailable false")
    func connectionFailed() async {
        MockURLProtocol.requestHandler = { _ in
            throw URLError(.cannotConnectToHost)
        }
        defer { MockURLProtocol.requestHandler = nil }

        let client = OllamaClient(session: MockHTTP.session())
        #expect(await client.isAvailable() == false)
        await #expect(throws: OllamaError.unavailable) {
            try await client.chat(
                model: "m",
                messages: [ChatMessage(role: "user", content: "x")],
                formatJSON: false,
                temperature: 0
            )
        }
    }

    @Test(arguments: [
        "http://evil.example",
        "https://192.168.1.1:11434",
        "file:///tmp",
    ])
    func notLoopback(_ raw: String) throws {
        let url = try #require(URL(string: raw))
        #expect(!OllamaClient.isLoopbackURL(url))
    }
}
