import SwiftUI
import FocusKit

/// The parts of a phone that are not the app: the status bar at the top, the
/// navigation bar under it, and the home indicator at the bottom.
///
/// These are drawn rather than taken from the system. On iOS the real status bar
/// and home indicator sit in the safe area and look much like this; on macOS
/// there are none, and without them a phone screen in a Mac window reads as a
/// desktop app. Drawing them means one set of proportions to look at on either
/// machine. On a device the real ones take over and these come out — see
/// `RootScreen`.

// MARK: - Status bar

/// Time on the left, radio and battery on the right, the island between them.
///
/// The clock has no AM/PM: an iPhone's status bar leaves it off even where the
/// rest of the system is set to twelve hours.
public struct StatusBar: View {

    private let time: TimeOfDay

    public init(time: TimeOfDay) {
        self.time = time
    }

    public var body: some View {
        ZStack {
            island

            HStack(spacing: 0) {
                Text(face)
                    .font(Token.sans(15, .semibold))
                    .foregroundStyle(Token.text)
                    .frame(width: 54, alignment: .center)

                Spacer(minLength: 0)

                HStack(spacing: 5) {
                    Image(systemName: "cellularbars")
                    Image(systemName: "wifi")
                    Image(systemName: "battery.75")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Token.text)
                .frame(width: 66, alignment: .center)
            }
            .padding(.horizontal, 14)
        }
        .frame(height: 54)
        .frame(maxWidth: .infinity)
    }

    /// 12-hour, no suffix, no leading zero — "8:21", not "08:21 PM".
    private var face: String {
        let hour = time.hour % 12 == 0 ? 12 : time.hour % 12
        return String(format: "%d:%02d", hour, time.minute)
    }

    private var island: some View {
        RoundedRectangle(cornerRadius: 18)
            .fill(Color.black)
            .frame(width: 112, height: 33)
    }
}

// MARK: - Navigation bar

/// A large left-aligned title with one control beside it, which is what an
/// iPhone shows at the top of a list before it is scrolled.
public struct NavBar<Trailing: View>: View {

    private let title: String
    private let subtitle: String?
    private let trailing: Trailing

    public init(
        title: String,
        subtitle: String? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(Token.sans(30, .semibold))
                .foregroundStyle(Token.text)

            Spacer(minLength: 12)

            if let subtitle {
                Text(subtitle)
                    .font(Token.sans(14))
                    .foregroundStyle(Token.textMuted)
            }

            trailing
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 6 }
        }
    }
}

/// The bar a modal screen gets instead: a word on each side, the title between.
///
/// Cancel and Save sit up here rather than at the foot of the form because that
/// is where an iPhone puts them, and because a form long enough to scroll would
/// otherwise hide its own Save.
public struct ModalBar: View {

    private let title: String
    private let cancel: () -> Void
    private let confirm: () -> Void
    private let confirmLabel: String

    public init(
        title: String,
        confirmLabel: String = "Save",
        cancel: @escaping () -> Void,
        confirm: @escaping () -> Void
    ) {
        self.title = title
        self.confirmLabel = confirmLabel
        self.cancel = cancel
        self.confirm = confirm
    }

    public var body: some View {
        ZStack {
            Text(title)
                .font(Token.sans(16, .semibold))
                .foregroundStyle(Token.text)
                .lineLimit(1)
                .padding(.horizontal, 76)

            HStack {
                word("Cancel", weight: .regular, side: .leading, action: cancel)
                Spacer(minLength: 0)
                word(confirmLabel, weight: .semibold, side: .trailing, action: confirm)
            }
        }
        .frame(height: Token.minimumTouchTarget)
        .frame(maxWidth: .infinity)
    }

    private func word(
        _ text: String,
        weight: Font.Weight,
        side: Alignment,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(text)
                .font(Token.sans(16, weight))
                .foregroundStyle(Token.accent)
                .frame(minWidth: 64, minHeight: Token.minimumTouchTarget, alignment: side)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Add button

/// The circle beside the title. A plus and nothing else: it is the only thing
/// the screen can add.
public struct AddButton: View {

    private let action: () -> Void

    public init(action: @escaping () -> Void) {
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Token.ground)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Token.accent))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add an activity")
    }
}

// MARK: - Home indicator

public struct HomeIndicator: View {

    public init() {}

    public var body: some View {
        RoundedRectangle(cornerRadius: 2.5)
            .fill(Token.text.opacity(0.9))
            .frame(width: 140, height: 5)
            .frame(height: 24)
            .frame(maxWidth: .infinity)
    }
}
