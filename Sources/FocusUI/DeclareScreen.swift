import SwiftUI

/// Declaring an intention: the only thing the app ever asks the user to supply.
///
/// Everything else it works out. Keeping this screen short is the point — each
/// extra field is a reason not to finish setting it up.
public struct DeclareScreen: View {

    @State private var activity: String
    @State private var from: String
    @State private var until: String
    @State private var weekdays: Set<Int>

    private let placeName: String
    private let shielded: [String]
    private let shieldingAvailable: Bool

    public init(
        activity: String = "Writing",
        from: String = "19:00",
        until: String = "20:00",
        weekdays: Set<Int> = [0, 1, 2, 3, 4],
        placeName: String = "Home",
        shielded: [String] = ["Instagram", "X", "Mail"],
        shieldingAvailable: Bool = true
    ) {
        _activity = State(initialValue: activity)
        _from = State(initialValue: from)
        _until = State(initialValue: until)
        _weekdays = State(initialValue: weekdays)
        self.placeName = placeName
        self.shielded = shielded
        self.shieldingAvailable = shieldingAvailable
    }

    private let dayLabels = ["M", "T", "W", "T", "F", "S", "S"]

    public var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("New intention")
                .font(Token.sans(22, .semibold))
                .foregroundStyle(Token.text)

            field("What you mean to do") {
                TextField("", text: $activity)
                    .textFieldStyle(.plain)
                    .font(Token.sans(18))
                    .foregroundStyle(Token.text)
            }

            HStack(spacing: 20) {
                field("From") {
                    TextField("", text: $from)
                        .textFieldStyle(.plain)
                        .font(Token.mono(18))
                        .foregroundStyle(Token.text)
                }
                field("Until") {
                    TextField("", text: $until)
                        .textFieldStyle(.plain)
                        .font(Token.mono(18))
                        .foregroundStyle(Token.text)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                label("On these days")
                HStack(spacing: 6) {
                    ForEach(0..<7, id: \.self) { index in
                        dayToggle(index)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                label("Where it happens")
                HStack(spacing: 10) {
                    Text(placeName)
                        .font(Token.sans(16))
                        .foregroundStyle(Token.text)
                    Spacer()
                    Text("detected")
                        .font(Token.sans(13))
                        .foregroundStyle(Token.textMuted)
                }
                .padding(15)
                .background(Token.surface)
                .clipShape(RoundedRectangle(cornerRadius: Token.radius))
            }

            VStack(alignment: .leading, spacing: 10) {
                label("Put away for the hour")
                HStack(spacing: 6) {
                    ForEach(shielded, id: \.self) { name in
                        Text(name)
                            .font(Token.sans(14))
                            .foregroundStyle(Token.text)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 9)
                            .background(Token.surface)
                            .clipShape(RoundedRectangle(cornerRadius: Token.radius))
                    }
                }
                if !shieldingAvailable {
                    Text("This phone can't put apps away. The app will still speak up before the hour.")
                        .font(Token.sans(13))
                        .lineSpacing(4)
                        .foregroundStyle(Token.textDim)
                }
            }

            Spacer(minLength: 0)

            Button(action: {}) {
                Text("Save")
                    .font(Token.sans(15, .semibold))
                    .foregroundStyle(Token.ground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Token.accent)
                    .clipShape(RoundedRectangle(cornerRadius: Token.radius))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Token.screenPadding)
        .padding(.top, 44)
        .padding(.bottom, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Token.ground)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(Token.sans(14))
            .foregroundStyle(Token.textMuted)
    }

    private func field<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            label(title)
            content()
                .padding(.vertical, 8)
            Rectangle()
                .fill(Token.border)
                .frame(height: 1)
        }
    }

    private func dayToggle(_ index: Int) -> some View {
        let on = weekdays.contains(index)
        return Button(action: {
            if on { weekdays.remove(index) } else { weekdays.insert(index) }
        }) {
            Text(dayLabels[index])
                .font(Token.mono(13))
                .foregroundStyle(on ? Token.accent : Token.textDim)
                .frame(maxWidth: .infinity)
                .frame(height: Token.minimumTouchTarget)
                .background(on ? Token.accent.opacity(0.14) : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: Token.radius)
                        .stroke(on ? Token.accent : Token.rule, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

#Preview("Declare") {
    DeclareScreen().frame(width: 390, height: 844)
}

#Preview("Declare — no shielding") {
    DeclareScreen(shieldingAvailable: false).frame(width: 390, height: 844)
}
