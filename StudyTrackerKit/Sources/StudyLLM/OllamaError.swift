import Foundation

/// Typed failures from the local Ollama HTTP client. Callers never see raw `URLError`.
public enum OllamaError: Error, Sendable, Equatable {
    /// Ollama is not reachable, refused the connection, or the base URL is not localhost.
    case unavailable
    /// The request exceeded its timeout (cold model loads often need a longer budget).
    case timeout
    /// HTTP status, JSON shape, or message content was not usable.
    case badResponse
}
