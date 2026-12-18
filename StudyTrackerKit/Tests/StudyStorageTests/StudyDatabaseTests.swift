import Foundation
import Testing

@testable import StudyStorage

@Suite("StudyDatabase")
struct StudyDatabaseTests {
    @Test("defaultURL lands under Application Support/StudyTracker")
    func defaultURL() {
        let url = StudyDatabase.defaultURL
        #expect(url.lastPathComponent == "studytracker.db")
        #expect(url.pathComponents.contains("StudyTracker"))
    }

    @Test("openPool creates a 0600 database file")
    func filePermissions() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "StudyTrackerTests-\(UUID().uuidString)",
                isDirectory: true
            )
        let url = directory.appendingPathComponent("studytracker.db")
        defer { try? FileManager.default.removeItem(at: directory) }

        _ = try StudyDatabase.openPool(at: url)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let permissions = attributes[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o600)

        let dirAttributes = try FileManager.default.attributesOfItem(atPath: directory.path)
        let dirPermissions = dirAttributes[.posixPermissions] as? NSNumber
        #expect(dirPermissions?.intValue == 0o700)
    }
}
