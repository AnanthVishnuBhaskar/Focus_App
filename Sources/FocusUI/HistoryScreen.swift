import SwiftUI
import FocusCore

/// One night's record, as History draws it.
public struct NightRecord: Identifiable, Equatable, Sendable {
    public let id: String
    public let dayLabel: String
    public let lit: Set<Int>
    public let outcome: SessionOutcome

    public var keptMinutes: Int { lit.count }

    public init(id: String, dayLabel: String, lit: Set<Int>, outcome: SessionOutcome) {
        self.id = id
        self.dayLabel = dayLabel
        self.lit = lit
        self.outcome = outcome
    }
}

/// What the app has noticed about when this person's hours hold.
public struct Pattern: Identifiable, Equatable, Sendable {
    public let id: String
    public let description: String
    public let held: Int
    public let outOf: Int

    /// Worth drawing attention to only when it is a strong signal either way.
    public var isNotable: Bool {
        guard outOf >= 4 else { return false }
        let rate = Double(held) / Double(outOf)
        return rate >= 0.75 || rate <= 0.3
    }

    public init(id: String, description: String, held: Int, outOf: Int) {
        self.id = id
        self.description = description
        self.held = held
        self.outOf = outOf
    }
}

/// The record, and what the app has made of it.
///
/// Ten hours stacked read before any number does — which is the whole reason
/// the band exists rather than a percentage.
public struct HistoryScreen: View {
    private let activity: String
    private let nights: [NightRecord]
    private let patterns: [Pattern]
    private let suggestion: String?

    public init(
        activity: String = "Writing",
        nights: [NightRecord],
        patterns: [Pattern] = [],
        suggestion: String? = nil
    ) {
        self.activity = activity
        self.nights = nights
        self.patterns = patterns
        self.suggestion = suggestion
    }

    private var heldCount: Int {
        nights.filter { $0.outcome == .held }.count
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text(activity)
                    .font(Token.sans(28, .semibold))
                    .kerning(-0.4)
                    .foregroundStyle(Token.text)
                Spacer()
                Text("\(heldCount) of the last \(nights.count) held")
                    .font(Token.sans(14))
                    .foregroundStyle(Token.textMuted)
            }

            VStack(spacing: 6) {
                ForEach(nights) { night in
                    HStack(spacing: 12) {
                        Text(night.dayLabel)
                            .font(Token.mono(11))
                            .foregroundStyle(Token.textDim)
                            .frame(width: 18, alignment: .leading)

                        HourBand(lit: night.lit, height: 16)

                        Text(night.outcome == .missed ? "out" : "\(night.keptMinutes)")
                            .font(Token.mono(11))
                            .foregroundStyle(night.outcome == .held ? Token.textMuted : Token.textDim)
                            .frame(width: 32, alignment: .trailing)
                    }
                }
            }

            if !patterns.isEmpty {
                Rectangle().fill(Token.rule).frame(height: 1)

                VStack(alignment: .leading, spacing: 12) {
                    Text("What seems to matter")
                        .font(Token.sans(15, .medium))
                        .foregroundStyle(Token.textMuted)

                    ForEach(patterns) { pattern in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(pattern.description)
                                .font(Token.sans(15))
                                .foregroundStyle(Token.text)
                            Spacer(minLength: 8)
                            Text("\(pattern.held)/\(pattern.outOf)")
                                .font(Token.mono(14))
                                .foregroundStyle(
                                    pattern.isNotable && pattern.held * 2 >= pattern.outOf
                                        ? Token.accent
                                        : Token.textDim
                                )
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            if let suggestion {
                VStack(alignment: .leading, spacing: 14) {
                    Rectangle().fill(Token.rule).frame(height: 1)

                    Text(suggestion)
                        .font(Token.sans(15))
                        .lineSpacing(4)
                        .foregroundStyle(Token.text)

                    HStack(spacing: 10) {
                        Button(action: {}) {
                            Text("Move it")
                                .font(Token.sans(15, .semibold))
                                .foregroundStyle(Token.ground)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(Token.accent)
                                .clipShape(RoundedRectangle(cornerRadius: Token.radius))
                        }
                        .buttonStyle(.plain)

                        Button(action: {}) {
                            Text("Leave it")
                                .font(Token.sans(15))
                                .foregroundStyle(Token.textMuted)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .overlay(
                                    RoundedRectangle(cornerRadius: Token.radius)
                                        .stroke(Token.border, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, Token.screenPadding)
        .padding(.top, 44)
        .padding(.bottom, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Token.ground)
    }
}

/// Ten plausible nights, for previews and the demo.
public func sampleNights() -> [NightRecord] {
    func night(_ id: String, _ day: String, _ ranges: [Range<Int>], _ outcome: SessionOutcome) -> NightRecord {
        var lit = Set<Int>()
        for range in ranges { lit.formUnion(range) }
        return NightRecord(id: id, dayLabel: day, lit: lit, outcome: outcome)
    }

    return [
        night("09", "09", [0..<31, 33..<60], .held),
        night("08", "08", [0..<60], .held),
        night("07", "07", [], .missed),
        night("05", "05", [0..<60], .held),
        night("04", "04", [0..<26], .broken),
        night("03", "03", [0..<60], .held),
        night("02", "02", [0..<57], .held),
        night("01", "01", [0..<60], .held),
        night("28", "28", [0..<60], .held),
        night("27", "27", [0..<52], .held)
    ]
}

public func samplePatterns() -> [Pattern] {
    [
        Pattern(id: "early", description: "Home by 18:45", held: 9, outOf: 10),
        Pattern(id: "late", description: "Still out at 19:10", held: 1, outOf: 5),
        Pattern(id: "thu", description: "Thursdays, any hour", held: 2, outOf: 8)
    ]
}

#Preview("History") {
    HistoryScreen(
        nights: sampleNights(),
        patterns: samplePatterns(),
        suggestion: "Thursday at seven hasn't worked since October. Half eight looks better."
    )
    .frame(width: 390, height: 844)
}
