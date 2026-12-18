import Foundation

/// Builds stable cache keys and goal hashes for classification.
///
/// `StudyClassify` cannot import CryptoKit, so the goal “hash” is the
/// normalized goal text. Tiny edits (case, punctuation, spacing) still
/// collapse to the same key, which is what the spec requires.
public enum CacheKey: Sendable {
    /// Lowercases, strips punctuation, and collapses whitespace.
    public static func normalizeGoal(_ goal: String) -> String {
        let lowered = goal.lowercased()
        let scalars = lowered.unicodeScalars.map { scalar -> Character in
            if CharacterSet.punctuationCharacters.contains(scalar)
                || CharacterSet.symbols.contains(scalar)
            {
                return " "
            }
            return Character(scalar)
        }
        return collapseWhitespace(String(scalars))
    }

    /// Stable cache identity for a session goal. Empty goals stay empty.
    public static func goalHash(_ goal: String) -> String {
        normalizeGoal(goal)
    }

    /// `bundle_id | domain | title-pattern`. Missing pieces become empty segments.
    public static func make(bundleID: String?, url: String?, windowTitle: String?) -> String {
        let bundle = (bundleID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let domain = host(from: url) ?? ""
        let title = titlePattern(windowTitle)
        return "\(sanitizeSegment(bundle))|\(sanitizeSegment(domain))|\(sanitizeSegment(title))"
    }

    /// Host of `url`, lowercased, without a trailing dot. `nil` when unparsable.
    public static func host(from url: String?) -> String? {
        guard let raw = url?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty
        else {
            return nil
        }
        if let host = host(fromURLString: raw) {
            return host
        }
        // Browser strings sometimes omit a scheme; URLComponents then treats the host as a path.
        return host(fromURLString: "https://\(raw)")
    }

    /// Title with unread prefixes, dates, and digits removed so cache hits survive churn.
    public static func titlePattern(_ title: String?) -> String {
        guard var text = title?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        else {
            return ""
        }
        text = stripUnreadPrefix(text)
        text = stripDates(text)
        text = text.lowercased()
        let withoutDigits = String(text.filter { !$0.isNumber })
        return collapseWhitespace(withoutDigits)
    }
}

extension CacheKey {
    fileprivate static func host(fromURLString raw: String) -> String? {
        guard let components = URLComponents(string: raw),
            var host = components.host?.lowercased(),
            !host.isEmpty
        else {
            return nil
        }
        if host.hasSuffix(".") {
            host.removeLast()
        }
        return host
    }

    fileprivate static func stripUnreadPrefix(_ title: String) -> String {
        guard title.first == "(" else { return title }
        var index = title.index(after: title.startIndex)
        var sawDigit = false
        while index < title.endIndex, title[index].isNumber {
            sawDigit = true
            index = title.index(after: index)
        }
        guard sawDigit, index < title.endIndex, title[index] == ")" else {
            return title
        }
        let rest = title[title.index(after: index)...]
        return String(rest).trimmingCharacters(in: .whitespaces)
    }

    fileprivate static func stripDates(_ title: String) -> String {
        var text = title
        let patterns = [
            #"\d{4}-\d{2}-\d{2}"#,
            #"\d{1,2}/\d{1,2}/\d{2,4}"#,
        ]
        for pattern in patterns {
            text = text.replacingOccurrences(
                of: pattern,
                with: " ",
                options: .regularExpression
            )
        }
        return text
    }

    fileprivate static func collapseWhitespace(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    fileprivate static func sanitizeSegment(_ text: String) -> String {
        text.replacingOccurrences(of: "|", with: "/")
    }
}
