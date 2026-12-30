import SwiftUI

/// The visual system, from `design/README.md`.
///
/// Colours are the single source of truth for both the app and the shield
/// extension, so the two cannot drift apart.
public enum Token {

    // MARK: Colour

    /// App background.
    public static let ground = Color(hex: 0x17150F)

    /// Lock screen and shield, which sit over other apps.
    public static let groundDeep = Color(hex: 0x0E0D0A)

    /// Raised blocks inside the app.
    public static let surface = Color(hex: 0x211E17)

    /// A notification on the lock screen.
    public static let surfaceLock = Color(hex: 0x1C1A14)

    /// Hairlines, and an unlit minute.
    public static let rule = Color(hex: 0x2C2820)

    /// Control outlines.
    public static let border = Color(hex: 0x3A352A)

    public static let text = Color(hex: 0xF2EEE4)
    public static let textSecondary = Color(hex: 0xC8C2B4)
    public static let textMuted = Color(hex: 0x8C8577)

    // The two below are **not text colours**, whatever their names suggest.
    // Measured against `ground`, textDim is 3.29:1 and textFaint 2.26:1, where
    // the floor for text is 4.5:1 — and the 3:1 allowance applies only from
    // 18pt, or 14pt bold, which nothing here is. They were carrying day-chip
    // letters, the "nothing yet" state and the note explaining why shielding is
    // absent; all of that now uses textMuted.
    //
    // Lifting them does not help: the same hue has to reach #87806D to clear
    // the floor, which is 4.64:1 against textMuted's 4.99:1 — no longer a step.
    // This palette has three legible greys, not five. Use them for marks and
    // fills that carry no information.

    /// Unlit marks and rules. Never words.
    public static let textDim = Color(hex: 0x6E6859)

    /// The faintest fill in the set. Never words.
    public static let textFaint = Color(hex: 0x55503F)

    /// A kept minute, the primary action, the app mark. The only accent there
    /// is: an hour is lit or it is not, which differs in lightness as well as
    /// hue, so it survives colourblindness and does not moralise about a
    /// missed evening.
    public static let accent = Color(hex: 0xE8A33D)

    /// Destructive fills — the panel behind a swiped row, which carries `text`
    /// on top of it. Deep and warm rather than the system's #FF3B30, which is a
    /// cold red and fights everything else here, but still unmistakably not
    /// another amber.
    public static let danger = Color(hex: 0xA8382A)

    /// Destructive *words*, on the ground colour. A fill dark enough to carry
    /// light text is too dark to be read as text itself: this is the same hue
    /// lifted until it clears four and a half to one against the background.
    public static let dangerText = Color(hex: 0xE0604A)

    // MARK: Type
    //
    // The design calls for IBM Plex Sans and IBM Plex Mono. Neither ships with
    // the system, and bundling them would mean carrying font files before the
    // app does anything useful — so this uses the system faces at the same
    // sizes and weights, with SF Mono standing in for Plex Mono. Swap in the
    // real faces when the app is worth dressing properly.
    //
    // The rule that matters is the split, not the family: if it is a quantity,
    // it is monospaced.

    public static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    public static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    // MARK: Metrics

    /// Controls only. Bands and rules are square.
    public static let radius: CGFloat = 6

    /// Lock-screen notifications, which the OS draws this way.
    public static let radiusNotification: CGFloat = 18

    public static let screenPadding: CGFloat = 24
    public static let minimumTouchTarget: CGFloat = 44
}

extension Color {
    /// `Color(hex: 0xE8A33D)` — keeps the token table readable against the
    /// design document, which lists hex.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
