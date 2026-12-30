import Foundation
import FocusCore

/// What happened during one session, a minute at a time.
///
/// Without location there is one thing the phone can honestly say about an
/// hour: whether the person reached for what they asked it to hold back. So a
/// minute is kept when no shielded app was in front, and unknown when the phone
/// could not tell -- which is not the same as failed.
public struct SessionMinute: Hashable, Codable, Sendable {
    public let offset: Int
    public let shieldedAppInFront: Bool
    public let unknown: Bool

    public init(offset: Int, shieldedAppInFront: Bool, unknown: Bool = false) {
        self.offset = offset
        self.shieldedAppInFront = shieldedAppInFront
        self.unknown = unknown
    }
}

extension SessionOutcome {
    /// How a session a person stopped differs from one that lapsed. Not an
    /// outcome of its own -- it is scored the same way -- but it reads
    /// differently, because they did not slip, they decided.
    ///
    /// `missed` cannot occur in this product: it needed a place to fail to
    /// arrive at. It is spelled here only because the enum still carries it.
    public func title(for name: String, endedEarly: Bool) -> String {
        switch self {
        case .held: return "\(name) held"
        case .broken, .missed: return endedEarly ? "\(name) ended early" : "\(name) broke"
        case .indeterminate: return "Not enough signal to say"
        }
    }
}

public struct SessionRecord: Identifiable, Codable, Sendable {
    public let id: UUID
    public let activityID: Activity.ID
    public let activityName: String

    /// The day it ran, for grouping by weekday in History.
    public let date: Date
    public let weekday: Weekday

    /// The length the person set, which is what it is scored against.
    public let plannedMinutes: Int

    /// How far in they got. Less than planned means they stopped.
    public let ranForMinutes: Int

    /// What the lead time was at the time, so History can ask whether telling
    /// yourself earlier actually helped.
    public let leadMinutes: Int

    public let minutes: [SessionMinute]
    public let shieldBypassed: Bool

    public init(
        id: UUID = UUID(),
        activityID: Activity.ID,
        activityName: String,
        date: Date,
        weekday: Weekday,
        plannedMinutes: Int,
        ranForMinutes: Int,
        leadMinutes: Int,
        minutes: [SessionMinute],
        shieldBypassed: Bool
    ) {
        self.id = id
        self.activityID = activityID
        self.activityName = activityName
        self.date = date
        self.weekday = weekday
        self.plannedMinutes = plannedMinutes
        self.ranForMinutes = ranForMinutes
        self.leadMinutes = leadMinutes
        self.minutes = minutes
        self.shieldBypassed = shieldBypassed
    }

    public var endedEarly: Bool { ranForMinutes < plannedMinutes }

    /// The stretches where a shielded app was in front, as (from, to) in
    /// minutes. This is what the bar is drawing, and what a tap puts in words.
    public var gaps: [(from: Int, to: Int)] {
        var out: [(from: Int, to: Int)] = []
        var start: Int?
        let byOffset = minutes.sorted { $0.offset < $1.offset }

        for minute in byOffset {
            let dark = minute.shieldedAppInFront && !minute.unknown
            if dark, start == nil { start = minute.offset }
            if !dark, let from = start {
                out.append((from: from, to: minute.offset))
                start = nil
            }
        }
        if let from = start { out.append((from: from, to: byOffset.count)) }
        return out
    }
}

// MARK: - Scoring

public extension SessionRecord {

    /// The record as the completion rule wants it.
    ///
    /// `atDeclaredPlace` is true for every minute. The rule was written when
    /// the app knew where you were; it no longer does, so there is no place to
    /// fail to be at and the whole weight falls on the shield. That also makes
    /// `missed` unreachable, which is correct rather than a loss.
    ///
    /// Minutes after the person stopped are counted as not kept. A session is
    /// scored against the length they set, not the part they did: thirty
    /// minutes of a ninety-minute session is a third of it, and calling that
    /// "held" would make the number mean nothing.
    var samples: [ContextSample] {
        let observed = minutes.sorted { $0.offset < $1.offset }
        var out = observed.map {
            ContextSample(
                offsetMin: $0.offset,
                atDeclaredPlace: true,
                shieldedAppForeground: $0.shieldedAppInFront,
                unknown: $0.unknown
            )
        }
        for offset in out.count..<max(out.count, plannedMinutes) {
            out.append(
                ContextSample(
                    offsetMin: offset,
                    atDeclaredPlace: true,
                    shieldedAppForeground: true
                )
            )
        }
        return out
    }

    var verdict: SessionVerdict {
        CompletionRule.classify(
            samples: samples,
            shieldBypassed: shieldBypassed,
            windowMinutes: plannedMinutes
        )
    }

    /// Minutes the phone could see at all. A minute it could not see is not a
    /// minute you failed, so it is excluded from both sides of the fraction.
    var usableMinutes: Int {
        samples.filter { !$0.unknown }.count
    }

    /// Minutes left alone, of the ones that could be seen.
    var keptMinutes: Int {
        samples.filter { !$0.shieldedAppForeground && !$0.unknown }.count
    }

    /// What the summary and History show, rounded once here so every surface
    /// shows the same number.
    ///
    /// Divided by the usable minutes, not the planned ones, so that it cannot
    /// disagree with the verdict beside it. A session half lost to a flat
    /// battery and clean for the rest is held, and reads 100% of what could be
    /// seen -- not 50% of a session nobody watched. Minutes after an early stop
    /// are not unknown, so those do count against it.
    var percentage: Int {
        Int((Double(keptMinutes) / Double(max(1, usableMinutes)) * 100).rounded())
    }

    var held: Bool { verdict.outcome == .held }
}
