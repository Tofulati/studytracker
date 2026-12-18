import Foundation
import StudyCore

/// Allowlist / blocklist matching for classification stage 1.
public enum Rules: Sendable {
    /// Built-in defaults. Ambiguous video sites are left to the LLM, not hard-coded.
    public static let defaults: [Rule] = onTaskApps + offTaskSocialDomains

    /// First matching label, or `nil` when no rule applies.
    ///
    /// Goal-scoped matches beat global matches. At the same scope, off-task
    /// beats on-task so a blocklist is not silently overridden by a broad allow.
    public static func match(
        rules: [Rule],
        bundleID: String?,
        windowTitle: String?,
        url: String?,
        goalHash: String?
    ) -> Label? {
        let applicable = rules.filter { rule in
            scopeApplies(rule.scope, goalHash: goalHash)
                && matches(
                    rule,
                    bundleID: bundleID,
                    windowTitle: windowTitle,
                    url: url
                )
        }
        guard !applicable.isEmpty else { return nil }

        let goalScoped = applicable.filter {
            if case .goal = $0.scope { return true }
            return false
        }
        let pool = goalScoped.isEmpty ? applicable : goalScoped
        if pool.contains(where: { $0.label == Label.offTask }) {
            return .offTask
        }
        if pool.contains(where: { $0.label == Label.onTask }) {
            return .onTask
        }
        return nil
    }

    /// Whether `rule` matches this activity, ignoring scope.
    public static func matches(
        _ rule: Rule,
        bundleID: String?,
        windowTitle: String?,
        url: String?
    ) -> Bool {
        let pattern = rule.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pattern.isEmpty else { return false }

        switch rule.kind {
        case .app:
            guard let bundleID, !bundleID.isEmpty else { return false }
            return bundleID.caseInsensitiveCompare(pattern) == .orderedSame
        case .domain:
            guard let host = CacheKey.host(from: url) else { return false }
            return domainMatches(host: host, pattern: pattern)
        case .titleContains:
            guard let windowTitle, !windowTitle.isEmpty else { return false }
            return windowTitle.range(of: pattern, options: [.caseInsensitive]) != nil
        }
    }

    /// Domain or subdomain match that rejects look-alikes (`notreddit.com`).
    public static func domainMatches(host: String, pattern: String) -> Bool {
        let host = host.lowercased()
        var pattern = pattern.lowercased()
        if pattern.hasPrefix(".") {
            pattern.removeFirst()
        }
        if pattern.hasSuffix(".") {
            pattern.removeLast()
        }
        guard !host.isEmpty, !pattern.isEmpty else { return false }
        return host == pattern || host.hasSuffix(".\(pattern)")
    }
}

extension Rules {
    fileprivate static func scopeApplies(_ scope: RuleScope, goalHash: String?) -> Bool {
        switch scope {
        case .global:
            return true
        case .goal(let hash):
            guard let goalHash, !goalHash.isEmpty else { return false }
            return hash == goalHash
        }
    }

    fileprivate static let onTaskApps: [Rule] = [
        Rule(kind: .app, pattern: "com.apple.Terminal", label: .onTask),
        Rule(kind: .app, pattern: "com.apple.dt.Xcode", label: .onTask),
        Rule(kind: .app, pattern: "com.microsoft.VSCode", label: .onTask),
        Rule(kind: .app, pattern: "com.todesktop.230313mzl4w4u92", label: .onTask),
        Rule(kind: .app, pattern: "com.apple.Preview", label: .onTask),
        Rule(kind: .app, pattern: "com.apple.Notes", label: .onTask),
    ]

    fileprivate static let offTaskSocialDomains: [Rule] = [
        Rule(kind: .domain, pattern: "facebook.com", label: .offTask),
        Rule(kind: .domain, pattern: "instagram.com", label: .offTask),
        Rule(kind: .domain, pattern: "twitter.com", label: .offTask),
        Rule(kind: .domain, pattern: "x.com", label: .offTask),
        Rule(kind: .domain, pattern: "tiktok.com", label: .offTask),
        Rule(kind: .domain, pattern: "reddit.com", label: .offTask),
    ]
}
