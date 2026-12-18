import StudyClassify
import StudyCore
import Testing

@Suite("Rules")
struct RulesTests {
    @Test("default Xcode app is on-task")
    func defaultXcodeOnTask() {
        let label = Rules.match(
            rules: Rules.defaults,
            bundleID: "com.apple.dt.Xcode",
            windowTitle: "StudyTracker",
            url: nil,
            goalHash: "databases"
        )
        #expect(label == .onTask)
    }

    @Test("default Reddit is off-task including subdomains")
    func defaultRedditOffTask() {
        let label = Rules.match(
            rules: Rules.defaults,
            bundleID: "com.apple.Safari",
            windowTitle: "reddit",
            url: "https://old.reddit.com/r/swift",
            goalHash: "databases"
        )
        #expect(label == .offTask)
    }

    @Test("YouTube is not a default rule")
    func youtubeLeftToLLM() {
        let label = Rules.match(
            rules: Rules.defaults,
            bundleID: "com.apple.Safari",
            windowTitle: "Lecture",
            url: "https://www.youtube.com/watch?v=1",
            goalHash: "networking lecture"
        )
        #expect(label == nil)
    }

    @Test("goal-scoped rule overrides a global rule")
    func goalOverridesGlobal() {
        let hash = CacheKey.goalHash("watch lecture")
        let rules = [
            Rule(kind: .domain, pattern: "youtube.com", label: .offTask, scope: .global),
            Rule(
                kind: .domain,
                pattern: "youtube.com",
                label: .onTask,
                scope: .goal(hash: hash)
            ),
        ]
        let label = Rules.match(
            rules: rules,
            bundleID: nil,
            windowTitle: nil,
            url: "https://youtube.com/watch",
            goalHash: hash
        )
        #expect(label == .onTask)
    }

    @Test("off-task beats on-task at the same scope")
    func offTaskWinsSameScope() {
        let rules = [
            Rule(kind: .app, pattern: "com.apple.Safari", label: .onTask),
            Rule(kind: .domain, pattern: "reddit.com", label: .offTask),
        ]
        let label = Rules.match(
            rules: rules,
            bundleID: "com.apple.Safari",
            windowTitle: "reddit",
            url: "https://reddit.com",
            goalHash: "g"
        )
        #expect(label == .offTask)
    }

    @Test(arguments: [
        ("old.reddit.com", "reddit.com", true),
        ("reddit.com", "reddit.com", true),
        ("notreddit.com", "reddit.com", false),
        ("evilreddit.com", "reddit.com", false),
        ("reddit.com.evil.test", "reddit.com", false),
    ])
    func domainLookalikes(host: String, pattern: String, expected: Bool) {
        #expect(Rules.domainMatches(host: host, pattern: pattern) == expected)
    }

    @Test("title_contains is case-insensitive")
    func titleContains() {
        let rule = Rule(kind: .titleContains, pattern: "B-Tree", label: .onTask)
        #expect(
            Rules.matches(
                rule,
                bundleID: nil,
                windowTitle: "review b-tree indexing",
                url: nil
            )
        )
        #expect(
            !Rules.matches(rule, bundleID: nil, windowTitle: "unrelated", url: nil)
        )
    }

    @Test("empty pattern never matches")
    func emptyPattern() {
        let rule = Rule(kind: .titleContains, pattern: "", label: .offTask)
        #expect(
            !Rules.matches(
                rule,
                bundleID: "x",
                windowTitle: "anything",
                url: "https://example.com"
            )
        )
        #expect(
            Rules.match(
                rules: [rule],
                bundleID: "x",
                windowTitle: "anything",
                url: nil,
                goalHash: "g"
            ) == nil
        )
    }

    @Test("empty rule list and nil fields miss")
    func emptyMiss() {
        #expect(
            Rules.match(
                rules: [],
                bundleID: nil,
                windowTitle: nil,
                url: nil,
                goalHash: nil
            ) == nil
        )
        let appRule = Rule(kind: .app, pattern: "com.apple.dt.Xcode", label: .onTask)
        #expect(!Rules.matches(appRule, bundleID: nil, windowTitle: nil, url: nil))
    }

    @Test("goal-scoped rule does not apply without a matching hash")
    func goalScopeRequiresHash() {
        let rules = [
            Rule(
                kind: .app,
                pattern: "com.apple.Safari",
                label: .onTask,
                scope: .goal(hash: "abc")
            )
        ]
        #expect(
            Rules.match(
                rules: rules,
                bundleID: "com.apple.Safari",
                windowTitle: nil,
                url: nil,
                goalHash: nil
            ) == nil
        )
        #expect(
            Rules.match(
                rules: rules,
                bundleID: "com.apple.Safari",
                windowTitle: nil,
                url: nil,
                goalHash: "other"
            ) == nil
        )
    }

    @Test("unknown-label rules do not produce a hit")
    func unknownLabelIgnored() {
        let rules = [Rule(kind: .app, pattern: "com.apple.Notes", label: .unknown)]
        #expect(
            Rules.match(
                rules: rules,
                bundleID: "com.apple.Notes",
                windowTitle: nil,
                url: nil,
                goalHash: "g"
            ) == nil
        )
    }
}
