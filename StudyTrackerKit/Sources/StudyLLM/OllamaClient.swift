import Foundation
import OSLog
import StudyCore

/// Thin `URLSession` client for Ollama `/api/chat` and `/api/tags` on localhost only.
///
/// Classification callers typically use a ~10s `requestTimeout`; summarization ~90s.
/// Timeouts are set on the client (or via `withTimeout(_:)`) because `OllamaChatting`
/// does not carry a per-call duration.
public struct OllamaClient: OllamaChatting, Sendable {
    /// Default base URL when none is configured (`http://localhost:11434`).
    public static let defaultBaseURL: URL = {
        var components = URLComponents()
        components.scheme = "http"
        components.host = "localhost"
        components.port = 11_434
        guard let url = components.url else {
            preconditionFailure("http://localhost:11434 must form a URL")
        }
        return url
    }()

    /// Seconds allowed for each `/api/chat` request.
    public let requestTimeout: TimeInterval
    /// Seconds allowed for `/api/tags` health checks.
    public let healthTimeout: TimeInterval

    private let baseURL: URL
    private let session: URLSession
    private let logger: Logger

    /// Creates a client that only talks to loopback hosts.
    ///
    /// - Parameters:
    ///   - baseURL: Ollama root URL. Non-localhost hosts make every call fail with `.unavailable`.
    ///   - requestTimeout: Per-chat timeout (default 10s for classification).
    ///   - healthTimeout: Health-check timeout (default 5s).
    ///   - session: Injected for tests; production uses an ephemeral session.
    ///   - logger: Optional logger; defaults to subsystem `tofulati.StudyTracker`.
    public init(
        baseURL: URL = OllamaClient.defaultBaseURL,
        requestTimeout: TimeInterval = 10,
        healthTimeout: TimeInterval = 5,
        session: URLSession? = nil,
        logger: Logger = Logger(
            subsystem: "tofulati.StudyTracker", category: "OllamaClient")
    ) {
        self.baseURL = baseURL
        self.requestTimeout = requestTimeout
        self.healthTimeout = healthTimeout
        self.logger = logger
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = max(requestTimeout, healthTimeout)
            config.timeoutIntervalForResource = max(requestTimeout, healthTimeout) + 5
            self.session = URLSession(configuration: config)
        }
    }

    /// Returns a copy with a different chat timeout (e.g. 90s for summaries).
    public func withTimeout(_ requestTimeout: TimeInterval) -> OllamaClient {
        OllamaClient(
            baseURL: baseURL,
            requestTimeout: requestTimeout,
            healthTimeout: healthTimeout,
            session: session,
            logger: logger
        )
    }

    /// Resolves `OLLAMA_URL` from the environment, then falls back to the default localhost URL.
    public static func baseURLFromEnvironment(
        _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        guard let raw = environment["OLLAMA_URL"], !raw.isEmpty,
            let url = URL(string: raw)
        else {
            return defaultBaseURL
        }
        return url
    }

    /// Resolves `OLLAMA_MODEL` from the environment. Empty when unset (spec: no code default).
    public static func modelFromEnvironment(
        _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String {
        environment["OLLAMA_MODEL"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// `true` when the host is loopback (`localhost`, `127.0.0.1`, or `::1`).
    public static func isLoopbackURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1"
    }

    /// Returns whether `GET /api/tags` succeeds on the configured loopback URL.
    public func isAvailable() async -> Bool {
        do {
            let _: TagsResponse = try await getJSON(
                path: "api/tags",
                timeout: healthTimeout
            )
            return true
        } catch {
            logger.info(
                "Ollama health check failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Posts a non-streaming `/api/chat` turn and returns trimmed assistant text.
    ///
    /// - Throws: `OllamaError` for empty inputs, transport failures, or unusable payloads.
    public func chat(
        model: String,
        messages: [ChatMessage],
        formatJSON: Bool,
        temperature: Double
    ) async throws -> String {
        guard !model.isEmpty else { throw OllamaError.badResponse }
        guard !messages.isEmpty else { throw OllamaError.badResponse }

        var body = ChatRequestBody(
            model: model,
            messages: messages.map { ChatRequestBody.Message(role: $0.role, content: $0.content) },
            stream: false,
            format: nil,
            options: ChatRequestBody.Options(temperature: temperature)
        )
        if formatJSON {
            body.format = "json"
        }

        let response: ChatResponseBody = try await postJSON(
            path: "api/chat",
            body: body,
            timeout: requestTimeout
        )
        let content = response.message.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { throw OllamaError.badResponse }
        return content
    }

    // MARK: - HTTP

    private func getJSON<T: Decodable>(path: String, timeout: TimeInterval) async throws -> T {
        var request = try makeRequest(path: path, method: "GET", timeout: timeout)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    private func postJSON<Body: Encodable, T: Decodable>(
        path: String,
        body: Body,
        timeout: TimeInterval
    ) async throws -> T {
        var request = try makeRequest(path: path, method: "POST", timeout: timeout)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            request.httpBody = try JSONEncoder().encode(body)
        } catch {
            throw OllamaError.badResponse
        }
        return try await send(request)
    }

    private func makeRequest(path: String, method: String, timeout: TimeInterval) throws
        -> URLRequest
    {
        guard Self.isLoopbackURL(baseURL) else {
            logger.error("Refusing non-localhost Ollama URL")
            throw OllamaError.unavailable
        }
        // `appending(path:)` keeps host/port and joins `/api/...` even when base has no trailing slash.
        let url = baseURL.appending(path: path)
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        return request
    }

    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw mapURLError(error)
        } catch {
            throw OllamaError.unavailable
        }

        guard let http = response as? HTTPURLResponse else {
            throw OllamaError.badResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            logger.debug(
                "Ollama HTTP \(http.statusCode, privacy: .public)")
            throw OllamaError.badResponse
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw OllamaError.badResponse
        }
    }

    private func mapURLError(_ error: URLError) -> OllamaError {
        switch error.code {
        case .timedOut:
            return .timeout
        case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .networkConnectionLost,
            .notConnectedToInternet, .secureConnectionFailed:
            return .unavailable
        default:
            return .unavailable
        }
    }
}

// MARK: - Wire types

private struct ChatRequestBody: Encodable, Sendable {
    struct Message: Encodable, Sendable {
        let role: String
        let content: String
    }

    struct Options: Encodable, Sendable {
        let temperature: Double
    }

    let model: String
    let messages: [Message]
    let stream: Bool
    var format: String?
    let options: Options

    enum CodingKeys: String, CodingKey {
        case model, messages, stream, format, options
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(model, forKey: .model)
        try container.encode(messages, forKey: .messages)
        try container.encode(stream, forKey: .stream)
        try container.encodeIfPresent(format, forKey: .format)
        try container.encode(options, forKey: .options)
    }
}

private struct ChatResponseBody: Decodable, Sendable {
    struct Message: Decodable, Sendable {
        let role: String?
        let content: String
    }

    let message: Message
}

private struct TagsResponse: Decodable, Sendable {
    let models: [TagModel]?

    struct TagModel: Decodable, Sendable {
        let name: String?
    }
}
