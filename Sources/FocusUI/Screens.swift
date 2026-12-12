import SwiftUI
import FocusCore

// The three screens that carry the hour band. Declare, the move offer, the
// shield and History are still only on the design canvas.
//
// Each takes its content as plain values rather than reaching for a store, so
// they can be previewed, screenshotted and tested without the app around them.

// MARK: - Today

/// The quiet default. Most evenings the app shows this and does nothing else.
public struct TodayScreen: View {
    private let activity: String
    private let window: String
    private let status: String
    private let countdown: String

    public init(
        activity: String = "Writing",
        window: String = "19:00–20:00 at home",
        status: String = "You're home. Nothing to do.",
        countdown: String = "1:05"
    ) {
        self.activity = activity
        self.window = window
        self.status = status
        self.countdown = countdown
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(activity)
                        .font(Token.sans(30, .semibold))
                        .kerning(-0.4)
                        .foregroundStyle(Token.text)
                    Text(window)
                        .font(Token.mono(13))
                        .foregroundStyle(Token.textMuted)
                }

                VStack(alignment: .leading, spacing: 9) {
                    HourBand(lit: [], height: 46)
                    HourBandAxis("19:00", "20:00")
                }

                HStack(spacing: 10) {
                    Circle()
                        .fill(Token.accent)
                        .frame(width: 7, height: 7)
                    Text(status)
                        .font(Token.sans(15))
                        .foregroundStyle(Token.text)
                    Spacer(minLength: 8)
                    Text(countdown)
                        .font(Token.mono(13))
                        .foregroundStyle(Token.textMuted)
                }
            }

            Rectangle()
                .fill(Token.rule)
                .frame(height: 1)

            Text("Most evenings the app does exactly this and nothing else.")
                .font(Token.sans(14))
                .lineSpacing(4)
                .foregroundStyle(Token.textMuted)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Token.screenPadding)
        .padding(.top, 44)
        .padding(.bottom, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Token.ground)
    }
}

// MARK: - The window

/// The hour, running. Deliberately almost empty: if the user is looking at
/// this screen they are not doing the thing.
public struct WindowScreen: View {
    private let activity: String
    private let endsAt: String
    private let elapsed: Int
    private let shielded: String

    public init(
        activity: String = "Writing",
        endsAt: String = "until 20:00",
        elapsed: Int = 22,
        shielded: String = "Instagram, X and Mail are away."
    ) {
        self.activity = activity
        self.endsAt = endsAt
        self.elapsed = elapsed
        self.shielded = shielded
    }

    private var remaining: Int { max(0, 60 - elapsed) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(activity)
                    .font(Token.sans(20, .medium))
                    .foregroundStyle(Token.text)
                Spacer()
                Text(endsAt)
                    .font(Token.mono(14))
                    .foregroundStyle(Token.textMuted)
            }

            Spacer(minLength: 24)

            VStack(alignment: .leading, spacing: 12) {
                HourBand(elapsed: elapsed, height: 184)
                HourBandAxis("19:00", "20:00")
            }

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(remaining)")
                    .font(Token.mono(54))
                    .kerning(-2)
                    .foregroundStyle(Token.text)
                Text("minutes left")
                    .font(Token.sans(16))
                    .foregroundStyle(Token.textMuted)
            }
            .padding(.top, 28)

            Spacer(minLength: 24)

            Text("\(shielded) Nothing is being counted or scored.")
                .font(Token.sans(14))
                .lineSpacing(5)
                .foregroundStyle(Token.textMuted)
        }
        .padding(.horizontal, Token.screenPadding)
        .padding(.top, 44)
        .padding(.bottom, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Token.ground)
    }
}

// MARK: - Close

/// What the hour came to. The verdict comes from `CompletionRule`, so this
/// screen cannot claim something the scoring would not.
public struct CloseScreen: View {
    private let verdict: SessionVerdict
    private let samples: [ContextSample]
    private let askConfirmation: Bool

    public init(
        verdict: SessionVerdict,
        samples: [ContextSample],
        askConfirmation: Bool = true
    ) {
        self.verdict = verdict
        self.samples = samples
        self.askConfirmation = askConfirmation
    }

    private var keptMinutes: Int {
        samples.filter { $0.atDeclaredPlace && !$0.shieldedAppForeground && !$0.unknown }.count
    }

    private var headline: String {
        switch verdict.outcome {
        case .held: return "The hour held"
        case .broken: return "The hour broke"
        case .missed: return "That one got away"
        case .indeterminate: return "Not enough to say"
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                Text("20:00")
                    .font(Token.mono(13))
                    .foregroundStyle(Token.textMuted)
                Text(headline)
                    .font(Token.sans(30, .semibold))
                    .kerning(-0.4)
                    .foregroundStyle(Token.text)
            }

            VStack(alignment: .leading, spacing: 11) {
                HourBand(samples: samples, height: 78)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(keptMinutes)")
                        .font(Token.mono(28))
                        .foregroundStyle(Token.accent)
                    Text("of 60 minutes")
                        .font(Token.mono(15))
                        .foregroundStyle(Token.textDim)
                }
            }

            if askConfirmation {
                Rectangle()
                    .fill(Token.rule)
                    .frame(height: 1)

                VStack(alignment: .leading, spacing: 14) {
                    Text("Did the writing happen?")
                        .font(Token.sans(18, .medium))
                        .foregroundStyle(Token.text)
                    Text("The phone can tell you stayed put. It can't tell whether you wrote.")
                        .font(Token.sans(14))
                        .lineSpacing(4)
                        .foregroundStyle(Token.textMuted)

                    HStack(spacing: 10) {
                        ConfirmationButton(title: "It did")
                        ConfirmationButton(title: "It didn't")
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Token.screenPadding)
        .padding(.top, 44)
        .padding(.bottom, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Token.ground)
    }
}

private struct ConfirmationButton: View {
    let title: String

    var body: some View {
        Button(action: {}) {
            Text(title)
                .font(Token.sans(15))
                .foregroundStyle(Token.text)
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

// MARK: - Previews

/// Fifty-eight of sixty: two minutes away at the half hour.
public func sampleHeldSession() -> [ContextSample] {
    (0..<60).map { minute in
        ContextSample(
            offsetMin: minute,
            atDeclaredPlace: !(minute == 30 || minute == 31)
        )
    }
}

#Preview("Today") {
    TodayScreen().frame(width: 390, height: 844)
}

#Preview("Window") {
    WindowScreen().frame(width: 390, height: 844)
}

#Preview("Close") {
    let samples = sampleHeldSession()
    return CloseScreen(
        verdict: CompletionRule.classify(
            samples: samples, shieldBypassed: false, windowMinutes: 60
        ),
        samples: samples
    )
    .frame(width: 390, height: 844)
}
