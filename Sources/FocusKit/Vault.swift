import Foundation

/// Where the schedule lives between launches.
///
/// Until now the store held everything in memory, which is fine for a demo and
/// useless on a phone: declare a session, close the app, and it is gone. A
/// reminder app that forgets what you told it is not a reminder app.
///
/// JSON in Application Support rather than `UserDefaults`. Defaults is a
/// preferences store that happens to accept data, it is read eagerly at launch,
/// and a schedule is the app's documents — not a preference.
///
/// Nothing here throws at the caller. Losing the file should cost the person
/// their schedule, not the launch: a read that fails is an empty schedule, and a
/// write that fails is reported and dropped.
public struct Vault: Sendable {

    public struct Contents: Codable, Sendable {
        public var schedule: Schedule
        public var records: [SessionRecord]

        public init(schedule: Schedule = Schedule(), records: [SessionRecord] = []) {
            self.schedule = schedule
            self.records = records
        }
    }

    private let url: URL

    /// - Parameter url: where to keep it. Pass one in a test; leave it out and
    ///   it goes to Application Support, which is the right place for data the
    ///   person created and would be upset to lose.
    public init(url: URL? = nil) {
        if let url {
            self.url = url
            return
        }

        let support = (try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? FileManager.default.temporaryDirectory

        self.url = support
            .appendingPathComponent("Focus", isDirectory: true)
            .appendingPathComponent("schedule.json", isDirectory: false)
    }

    public func read() -> Contents? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Contents.self, from: data)
    }

    @discardableResult
    public func write(_ contents: Contents) -> Bool {
        let folder = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            // Written whole and swapped into place, so a crash midway through
            // leaves the previous schedule rather than half of this one.
            try encoder.encode(contents).write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
