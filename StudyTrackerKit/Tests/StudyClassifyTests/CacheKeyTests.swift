import StudyClassify
import Testing

@Suite("CacheKey")
struct CacheKeyTests {
    @Test("typical key joins bundle, host, and title pattern")
    func typicalKey() {
        let key = CacheKey.make(
            bundleID: "com.apple.Safari",
            url: "https://old.reddit.com/r/swift",
            windowTitle: "(3) Inbox — 12 unread"
        )
        #expect(key == "com.apple.safari|old.reddit.com|inbox — unread")
    }

    @Test("goal normalization collapses punctuation and spacing")
    func goalNormalization() {
        #expect(
            CacheKey.goalHash("  Review B-tree indexing!! ")
                == CacheKey.goalHash("review b tree indexing")
        )
    }

    @Test("empty inputs produce empty segments")
    func emptyInputs() {
        #expect(CacheKey.make(bundleID: nil, url: nil, windowTitle: nil) == "||")
        #expect(CacheKey.goalHash("") == "")
        #expect(CacheKey.goalHash("   ") == "")
        #expect(CacheKey.titlePattern(nil) == "")
        #expect(CacheKey.host(from: nil) == nil)
        #expect(CacheKey.host(from: "") == nil)
    }

    @Test(arguments: [
        ("https://example.com/a", "example.com"),
        ("https://WWW.Example.COM.", "www.example.com"),
        ("old.reddit.com/r/swift", "old.reddit.com"),
        ("not a url", nil as String?),
    ])
    func hostParsing(raw: String, expected: String?) {
        #expect(CacheKey.host(from: raw) == expected)
    }

    @Test(arguments: [
        ("(12) Chapter 4 Notes", "chapter notes"),
        ("Lecture 2026-12-18 slides", "lecture slides"),
        ("HW 3/18/26 draft", "hw draft"),
        ("No digits here", "no digits here"),
    ])
    func titlePatterns(raw: String, expected: String) {
        #expect(CacheKey.titlePattern(raw) == expected)
    }

    @Test("pipe characters in a title cannot break the key shape")
    func pipeSanitized() {
        let key = CacheKey.make(bundleID: "a|b", url: nil, windowTitle: "x|y")
        #expect(key.split(separator: "|", omittingEmptySubsequences: false).count == 3)
    }
}
