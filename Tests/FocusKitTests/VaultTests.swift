import XCTest
@testable import FocusKit

/// The schedule is the only thing in this app the person typed themselves, so
/// the file it lives in is worth asserting rather than trusting.
final class VaultTests: XCTestCase {

    private var folder: URL!
    private var vault: Vault!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("vault-\(UUID().uuidString)", isDirectory: true)
        // Deliberately *not* created here: writing has to make its own
        // directory, which is what the first launch on a phone asks of it.
        vault = Vault(url: folder.appendingPathComponent("schedule.json"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func yoga() -> Activity {
        Activity(
            name: "Yoga",
            start: TimeOfDay(hour: 7, minute: 0),
            end: TimeOfDay(hour: 7, minute: 45),
            days: [.monday, .wednesday, .friday],
            leadMinutes: 15,
            shieldedApps: ["com.example.one", "com.example.two"]
        )
    }

    func testNothingSavedYetReadsAsNothing() {
        XCTAssertNil(vault.read(), "a first launch has no file, which is not an error")
    }

    func testWriteCreatesItsOwnDirectory() {
        XCTAssertTrue(vault.write(Vault.Contents()))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
    }

    func testActivitySurvivesTheRoundTrip() throws {
        var schedule = Schedule()
        let saved = yoga()
        XCTAssertTrue(schedule.save(saved).isEmpty)

        XCTAssertTrue(vault.write(Vault.Contents(schedule: schedule, records: [])))

        let read = try XCTUnwrap(vault.read())
        let back = try XCTUnwrap(read.schedule.activities.first)

        // Every field, because any one of them going missing would look like the
        // person mistyped it rather than like a bug.
        XCTAssertEqual(back.id, saved.id)
        XCTAssertEqual(back.name, "Yoga")
        XCTAssertEqual(back.start, TimeOfDay(hour: 7, minute: 0))
        XCTAssertEqual(back.end, TimeOfDay(hour: 7, minute: 45))
        XCTAssertEqual(back.days, [.monday, .wednesday, .friday])
        XCTAssertEqual(back.leadMinutes, 15)
        XCTAssertEqual(back.shieldedApps, ["com.example.one", "com.example.two"])
    }

    func testWritingAgainReplacesRatherThanAppends() throws {
        var schedule = Schedule()
        XCTAssertTrue(schedule.save(yoga()).isEmpty)
        XCTAssertTrue(vault.write(Vault.Contents(schedule: schedule, records: [])))

        XCTAssertTrue(vault.write(Vault.Contents()))

        let read = try XCTUnwrap(vault.read())
        XCTAssertTrue(read.schedule.activities.isEmpty)
    }

    func testRubbishInTheFileReadsAsNothingRatherThanCrashing() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: folder.appendingPathComponent("schedule.json"))

        XCTAssertNil(vault.read(), "a corrupt file costs the schedule, not the launch")
    }
}
