import Foundation
import StudyCore

/// One labeled activity in `classification_cases.json`.
public struct ClassificationCase: Equatable, Sendable, Codable {
    /// Session goal the activity is judged against.
    public var goal: String
    /// Frontmost application name.
    public var app: String
    /// Bundle identifier when the fixture supplies one.
    public var bundleID: String?
    /// Window title, or `nil` when absent.
    public var title: String?
    /// Page URL, or `nil` when absent.
    public var url: String?
    /// Expected `on_task` or `off_task` label.
    public var expected: Label

    enum CodingKeys: String, CodingKey {
        case goal
        case app
        case bundleID = "bundle_id"
        case title
        case url
        case expected
    }

    /// Creates a case. Used by tests and by the JSON decoder.
    public init(
        goal: String,
        app: String,
        bundleID: String?,
        title: String?,
        url: String?,
        expected: Label
    ) {
        self.goal = goal
        self.app = app
        self.bundleID = bundleID
        self.title = title
        self.url = url
        self.expected = expected
    }

    /// Decodes a fixture row and rejects `unknown` or empty required fields.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        goal = try container.decode(String.self, forKey: .goal)
        app = try container.decode(String.self, forKey: .app)
        bundleID = try container.decodeIfPresent(String.self, forKey: .bundleID)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        url = try container.decodeIfPresent(String.self, forKey: .url)
        expected = try container.decode(Label.self, forKey: .expected)
    }

    /// Rejects empty goal/app and an `unknown` expected label.
    public static func validate(_ fixture: ClassificationCase) throws {
        if fixture.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw FixtureError.emptyGoal
        }
        if fixture.app.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw FixtureError.emptyApp
        }
        if fixture.expected == .unknown {
            throw FixtureError.unknownExpected
        }
    }
}

/// Failures while loading or validating the evaluation fixture.
public enum FixtureError: Error, Equatable, Sendable {
    /// File was missing or unreadable.
    case unreadable
    /// JSON was not an array of cases.
    case malformed
    /// A case had an empty goal.
    case emptyGoal
    /// A case had an empty app name.
    case emptyApp
    /// Expected label was `unknown`.
    case unknownExpected
    /// Fixture had no cases.
    case emptySet
}

/// Loads and validates `classification_cases.json`.
public enum FixtureLoader: Sendable {
    /// Decodes fixture JSON. Empty arrays and invalid rows throw.
    public static func load(from data: Data) throws -> [ClassificationCase] {
        let cases: [ClassificationCase]
        do {
            cases = try JSONDecoder().decode([ClassificationCase].self, from: data)
        } catch let error as FixtureError {
            throw error
        } catch {
            throw FixtureError.malformed
        }
        if cases.isEmpty {
            throw FixtureError.emptySet
        }
        for fixture in cases {
            try ClassificationCase.validate(fixture)
        }
        return cases
    }

    /// Reads a fixture file from disk.
    public static func load(from url: URL) throws -> [ClassificationCase] {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw FixtureError.unreadable
        }
        return try load(from: data)
    }
}
