import SwiftUI

// Two of the app's most important surfaces are not screens the app draws.
//
// A notification is content handed to `UNUserNotificationCenter`; a shield is a
// `ShieldConfiguration` struct handed to the system. In both cases iOS does the
// drawing, and the app supplies only strings, a colour and at most two button
// labels.
//
// The types below hold exactly what the platform accepts and nothing more, so a
// design that cannot be built cannot be expressed. The views are approximations
// for design review only — the real thing is drawn by iOS and will differ in
// metrics.

// MARK: - Notification

/// What `UNMutableNotificationContent` carries, for the two notifications this
/// app ever sends.
public struct NotificationCopy: Equatable, Sendable {
    public let title: String
    public let body: String

    /// `UNNotificationAction` titles. Two is the practical limit before iOS
    /// collapses them into a menu.
    public let actions: [String]

    public init(title: String, body: String, actions: [String] = []) {
        self.title = title
        self.body = body
        self.actions = Array(actions.prefix(2))
    }

    /// Sent when the context says the session is marginal.
    public static func nudge(minutesOut: Int, startsAt: String) -> NotificationCopy {
        NotificationCopy(
            title: "You're usually home by now",
            body: "Writing starts at \(startsAt). You're about \(minutesOut) minutes out."
        )
    }

    /// Sent when the session looks lost, with a concrete alternative.
    public static func moveOffer(proposed: String, reason: String) -> NotificationCopy {
        NotificationCopy(
            title: "Seven looks unlikely tonight",
            body: reason,
            actions: ["Move to \(proposed)", "Leave it"]
        )
    }
}

/// An approximation of a notification on the lock screen, for design review.
public struct NotificationPreview: View {
    private let copy: NotificationCopy
    private let clock: String
    private let date: String

    public init(copy: NotificationCopy, clock: String = "18:40", date: String = "Wednesday 9 December") {
        self.copy = copy
        self.clock = clock
        self.date = date
    }

    public var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                Text(date)
                    .font(Token.sans(14))
                    .foregroundStyle(Token.textMuted)
                Text(clock)
                    .font(Token.mono(72, .light))
                    .kerning(-3)
                    .foregroundStyle(Token.text)
            }
            .padding(.top, 36)

            Spacer(minLength: 24)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 9) {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Token.accent)
                        .frame(width: 18, height: 18)
                    Text("Focus")
                        .font(Token.sans(13, .medium))
                        .foregroundStyle(Token.textSecondary)
                    Spacer()
                    Text("now")
                        .font(Token.mono(12))
                        .foregroundStyle(Token.textMuted)
                }

                Text(copy.title)
                    .font(Token.sans(16, .semibold))
                    .foregroundStyle(Token.text)

                Text(copy.body)
                    .font(Token.sans(15))
                    .lineSpacing(3)
                    .foregroundStyle(Token.textSecondary)

                if !copy.actions.isEmpty {
                    HStack(spacing: 9) {
                        ForEach(Array(copy.actions.enumerated()), id: \.offset) { index, title in
                            Text(title)
                                .font(Token.sans(14, index == 0 ? .semibold : .medium))
                                .foregroundStyle(index == 0 ? Token.ground : Token.text)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(index == 0 ? Token.accent : Token.rule)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .padding(.top, 6)
                }
            }
            .padding(16)
            .background(Token.surfaceLock)
            .clipShape(RoundedRectangle(cornerRadius: Token.radiusNotification))
            .padding(.horizontal, 16)
            .padding(.bottom, 34)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Token.groundDeep)
    }
}

// MARK: - Shield

/// Everything `ShieldConfiguration` lets an app decide.
///
/// Deliberately this short. The canvas design once had the hour band on the
/// shield; there is no slot for it. The only picture it takes is a `UIImage`
/// whose size and placement the system chooses, which is a poor home for a
/// sixty-minute measure, so the band stays in the app where it reads.
public struct ShieldCopy: Equatable, Sendable {
    public let title: String
    public let subtitle: String
    public let primaryButton: String
    public let secondaryButton: String

    public init(
        title: String,
        subtitle: String,
        primaryButton: String,
        secondaryButton: String
    ) {
        self.title = title
        self.subtitle = subtitle
        self.primaryButton = primaryButton
        self.secondaryButton = secondaryButton
    }

    /// The shield as it should read: what is happening, when it ends, and an
    /// honest way out. Opening the app anyway is recorded, not punished.
    public static func forApp(named app: String, keptMinutes: Int, endsAt: String) -> ShieldCopy {
        ShieldCopy(
            title: "\(app) is away",
            subtitle: "\(keptMinutes) of 60 minutes kept. Back at \(endsAt).",
            primaryButton: "Alright",
            secondaryButton: "Open it anyway"
        )
    }
}

/// An approximation of the shield, for design review. iOS draws the real one.
public struct ShieldPreview: View {
    private let copy: ShieldCopy

    public init(copy: ShieldCopy) {
        self.copy = copy
    }

    public var body: some View {
        VStack(spacing: 28) {
            Spacer()

            VStack(spacing: 10) {
                Text(copy.title)
                    .font(Token.sans(26, .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Token.text)
                Text(copy.subtitle)
                    .font(Token.sans(16))
                    .lineSpacing(4)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Token.textMuted)
            }

            VStack(spacing: 10) {
                Text(copy.primaryButton)
                    .font(Token.sans(15, .semibold))
                    .foregroundStyle(Token.ground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Token.accent)
                    .clipShape(RoundedRectangle(cornerRadius: Token.radius))

                Text(copy.secondaryButton)
                    .font(Token.sans(15))
                    .foregroundStyle(Token.textMuted)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .overlay(
                        RoundedRectangle(cornerRadius: Token.radius)
                            .stroke(Token.rule, lineWidth: 1)
                    )
            }

            Spacer()
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Token.groundDeep)
    }
}

#Preview("Nudge") {
    NotificationPreview(copy: .nudge(minutesOut: 25, startsAt: "seven"))
        .frame(width: 390, height: 844)
}

#Preview("Move offer") {
    NotificationPreview(
        copy: .moveOffer(
            proposed: "20:00",
            reason: "You're 40 minutes out, and you usually need a quarter of an hour to settle. Eight works most Wednesdays."
        ),
        clock: "18:48"
    )
    .frame(width: 390, height: 844)
}

#Preview("Shield") {
    ShieldPreview(copy: .forApp(named: "Instagram", keptMinutes: 22, endsAt: "eight"))
        .frame(width: 390, height: 844)
}
