import SwiftUI
import FocusKit

/// Declaring an activity, or changing one.
///
/// Everything the app knows, you typed here. The form is also where the
/// schedule's rules are enforced, because Screen Time will not enforce them: an
/// overlapping schedule stops the earlier one without saying so, so a collision
/// has to be refused when it is typed rather than discovered on the phone.
///
/// The times use the system's own picker rather than a text field with AM/PM
/// buttons. It is the control an iPhone user already knows, it follows their
/// 12- or 24-hour setting, and it makes an invalid time impossible to enter —
/// which removes a whole class of parsing bug the prototype had to handle.
public struct ActivityScreen: View {

    // Deliberately not an @ObservedObject. The store publishes the clock, and
    // observing it would redraw this form every ten seconds -- which discards
    // whatever is half-typed into it. A form needs the schedule's opinion, not
    // its heartbeat, so it takes the two functions it actually uses.
    private let validate: (Activity) -> [Schedule.Problem]
    private let commitSave: (Activity) -> Void
    private let onSave: () -> Void
    private let onCancel: () -> Void

    @State private var draft: Activity
    @State private var from: Date
    @State private var until: Date
    @State private var problems: [Schedule.Problem] = []

    private let calendar = Calendar.current

    public init(
        activity: Activity,
        validate: @escaping (Activity) -> [Schedule.Problem],
        save: @escaping (Activity) -> Void,
        onSave: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.validate = validate
        self.commitSave = save
        self.onSave = onSave
        self.onCancel = onCancel
        _draft = State(initialValue: activity)
        _from = State(initialValue: Self.date(from: activity.start))
        _until = State(initialValue: Self.date(from: activity.end))
    }

    /// The common case: a form backed by the store.
    public init(
        store: FocusStore,
        activity: Activity,
        onSave: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        // Captured strongly: the store does not hold the form, so there is no
        // cycle, and the form lives only as long as it is on screen. What it
        // must not do is *observe* the store, which is why it takes functions
        // rather than the object.
        self.init(
            activity: activity,
            validate: { activity in store.problems(with: activity) },
            save: { activity in _ = store.save(activity) },
            onSave: onSave,
            onCancel: onCancel
        )
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                title
                nameField
                times
                days
                leadTime
                apps

                // Reserves its line so the form does not jump when a problem
                // appears or clears.
                Text(problems.first?.said ?? " ")
                    .font(Token.sans(13))
                    .foregroundStyle(Token.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 17, alignment: .leading)

                save
            }
            .padding(Token.screenPadding)
        }
        .background(Token.ground)
        .environment(\.colorScheme, .dark)
        .onAppear { problems = validate(draft) }
        .onChange(of: from) { _ in commit() }
        .onChange(of: until) { _ in commit() }
    }

    // MARK: - Parts

    private var title: some View {
        HStack(spacing: 12) {
            Button(action: onCancel) {
                Image(systemName: "chevron.left")
                    .font(Token.sans(17))
                    .foregroundStyle(Token.textMuted)
                    .frame(width: Token.minimumTouchTarget,
                           height: Token.minimumTouchTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")

            Text(draft.name.isEmpty ? "New activity" : draft.name)
                .font(Token.sans(22, .semibold))
                .foregroundStyle(Token.text)
        }
        .padding(.leading, -12)
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What you mean to do")
                .font(Token.sans(14))
                .foregroundStyle(Token.textMuted)

            TextField("Writing", text: $draft.name)
                .textFieldStyle(.plain)
                .font(Token.sans(18))
                .foregroundStyle(Token.text)
                .tint(Token.accent)
                .environment(\.colorScheme, .dark)
                .padding(.vertical, 10)
                .padding(.horizontal, 10)
                .background(
                    RoundedRectangle(cornerRadius: Token.radius)
                        .fill(Token.surface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Token.radius)
                        .stroke(Token.border, lineWidth: 1)
                )
                // The whole box takes the tap, not just the glyphs in it.
                .contentShape(RoundedRectangle(cornerRadius: Token.radius))
        }
    }

    private var times: some View {
        HStack(alignment: .top, spacing: 12) {
            timeField("From", $from)
            timeField("Until", $until)
        }
    }

    /// The system's picker, in a container that belongs to this app.
    ///
    /// Left to itself it draws as a light-mode control on a dark screen, which
    /// is what made it look like a piece of a different application.
    private func timeField(_ label: String, _ value: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(Token.sans(14))
                .foregroundStyle(Token.textMuted)

            // No box of our own around this. A DatePicker draws its own field --
            // a bezel on macOS, a pill on iOS -- and wrapping it in a
            // Token.surface rectangle produced two nested rectangles, the inner
            // one AppKit's and deaf to the dark theme. There is no supported way
            // to suppress that chrome, so the native field *is* the field.
            clock(value)
                .tint(Token.accent)
                .frame(minHeight: Token.minimumTouchTarget, alignment: .leading)
                .accessibilityLabel(label)
        }
        // Two equal columns, which the box used to give for free.
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The compact style is what makes this look right on a phone: a dark
    /// rounded pill showing the time in the accent colour, tapped to open a
    /// wheel. macOS has no compact style, and shows a stepper field.
    @ViewBuilder
    private func clock(_ value: Binding<Date>) -> some View {
        #if os(iOS)
        DatePicker("", selection: value, displayedComponents: .hourAndMinute)
            .labelsHidden()
            .datePickerStyle(.compact)
        #else
        DatePicker("", selection: value, displayedComponents: .hourAndMinute)
            .labelsHidden()
        #endif
    }

    private var days: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("On these days")
                .font(Token.sans(14))
                .foregroundStyle(Token.textMuted)

            HStack(spacing: 6) {
                ForEach(Weekday.allCases, id: \.self) { day in
                    let on = draft.days.contains(day)
                    Button {
                        toggle(day)
                    } label: {
                        Text(day.initial)
                            .font(Token.mono(12))
                            .foregroundStyle(on ? Token.accent : Token.textDim)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(
                                RoundedRectangle(cornerRadius: Token.radius)
                                    .fill(on ? Token.accent.opacity(0.14) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: Token.radius)
                                    .stroke(on ? Token.accent : Token.rule, lineWidth: 1)
                            )
                            // Color.clear draws nothing and catches nothing, so
                            // an unselected chip had no interior to click: only
                            // the glyph and the hairline border were live.
                            .contentShape(RoundedRectangle(cornerRadius: Token.radius))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(day.name)
                    .accessibilityAddTraits(on ? [.isSelected] : [])
                }
            }
        }
    }

    private static let leadChoices = [0, 15, 30, 60, 120]

    private var leadTime: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tell me beforehand")
                .font(Token.sans(14))
                .foregroundStyle(Token.textMuted)

            HStack(spacing: 6) {
                ForEach(Self.leadChoices, id: \.self) { minutes in
                    let on = draft.leadMinutes == minutes
                    Button {
                        draft.leadMinutes = minutes
                        commit()
                    } label: {
                        Text(label(for: minutes))
                            .font(Token.mono(12))
                            .foregroundStyle(on ? Token.accent : Token.textDim)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(
                                RoundedRectangle(cornerRadius: Token.radius)
                                    .fill(on ? Token.accent.opacity(0.14) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: Token.radius)
                                    .stroke(on ? Token.accent : Token.rule, lineWidth: 1)
                            )
                            // Color.clear draws nothing and catches nothing, so
                            // an unselected chip had no interior to click: only
                            // the glyph and the hairline border were live.
                            .contentShape(RoundedRectangle(cornerRadius: Token.radius))
                    }
                    .buttonStyle(.plain)
                }
            }

            Text("Set per activity: the warning that suits sitting down to "
                 + "write is not the one that suits going for a run.")
                .font(Token.sans(12))
                .foregroundStyle(Token.textFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func label(for minutes: Int) -> String {
        switch minutes {
        case 0: return "none"
        case ..<60: return "\(minutes)m"
        case 60: return "1h"
        default: return "\(minutes / 60)h"
        }
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Put away while it runs")
                .font(Token.sans(14))
                .foregroundStyle(Token.textMuted)

            if draft.shieldedApps.isEmpty {
                Text("Nothing yet.")
                    .font(Token.sans(14))
                    .foregroundStyle(Token.textDim)
            } else {
                Text(draft.shieldedApps.joined(separator: ", "))
                    .font(Token.sans(14))
                    .foregroundStyle(Token.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Choosing apps needs FamilyActivityPicker, which needs the
            // entitlement. Until Apple grants it there is nothing honest to
            // put here, so this says so rather than offering a picker that
            // cannot work.
            Text("Choosing apps needs Apple's Screen Time permission, which "
                 + "this build does not have yet.")
                .font(Token.sans(12))
                .foregroundStyle(Token.textFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var save: some View {
        Button {
            if commit().isEmpty {
                commitSave(draft)
                onSave()
            }
        } label: {
            Text("Save")
                .font(Token.sans(15, .semibold))
                .foregroundStyle(Token.ground)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(
                    RoundedRectangle(cornerRadius: Token.radius)
                        .fill(Token.accent)
                )
                .contentShape(RoundedRectangle(cornerRadius: Token.radius))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Keeping the draft honest

    /// Takes the tap, always, and reports what the result looks like.
    ///
    /// This used to put a day back when adding it caused a collision. Two
    /// attempts at deciding *which* problems should count failed in the user's
    /// hands, and the idea is wrong regardless: a control that silently undoes
    /// what you just did reads as broken, and there is no way to tell the
    /// difference from the outside. Save is the gate. The form says why.
    private func toggle(_ day: Weekday) {
        if draft.days.contains(day) {
            draft.days.remove(day)
        } else {
            draft.days.insert(day)
        }
        problems = validate(draft)
    }

    /// Reads the pickers into the draft and asks the schedule what is wrong.
    /// Nothing is saved here; the person is only told.
    /// Reads the pickers into the draft and checks it. Returns the verdict
    /// rather than leaving the caller to read `problems` back: a @State write is
    /// not reliably visible to the same closure that made it.
    @discardableResult
    private func commit() -> [Schedule.Problem] {
        draft.start = Self.time(from: from, calendar: calendar)
        draft.end = Self.time(from: until, calendar: calendar)
        let found = validate(draft)
        problems = found
        return found
    }

    // MARK: - Dates in, times out

    private static func date(from time: TimeOfDay) -> Date {
        let calendar = Calendar.current
        let midnight = calendar.startOfDay(for: Date())
        return calendar.date(
            byAdding: .minute, value: time.minutes, to: midnight
        ) ?? midnight
    }

    private static func time(from date: Date, calendar: Calendar) -> TimeOfDay {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return TimeOfDay(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }
}
