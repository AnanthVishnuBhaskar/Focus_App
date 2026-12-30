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

    @ObservedObject private var store: FocusStore
    private let onSave: () -> Void
    private let onCancel: () -> Void

    @State private var draft: Activity
    @State private var from: Date
    @State private var until: Date
    @State private var problems: [Schedule.Problem] = []

    private let calendar = Calendar.current

    public init(
        store: FocusStore,
        activity: Activity,
        onSave: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.store = store
        self.onSave = onSave
        self.onCancel = onCancel
        _draft = State(initialValue: activity)
        _from = State(initialValue: Self.date(from: activity.start))
        _until = State(initialValue: Self.date(from: activity.end))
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
                .padding(.vertical, 8)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Token.border).frame(height: 1)
                }
        }
    }

    private var times: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("From")
                    .font(Token.sans(14))
                    .foregroundStyle(Token.textMuted)
                DatePicker("", selection: $from, displayedComponents: .hourAndMinute)
                    .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Until")
                    .font(Token.sans(14))
                    .foregroundStyle(Token.textMuted)
                DatePicker("", selection: $until, displayedComponents: .hourAndMinute)
                    .labelsHidden()
            }
            Spacer(minLength: 0)
        }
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
            commit()
            if problems.isEmpty {
                store.save(draft)
                onSave()
            }
        } label: {
            Text("Save")
                .font(Token.sans(15, .semibold))
                .foregroundStyle(Token.ground)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(
                    RoundedRectangle(cornerRadius: Token.radius)
                        .fill(problems.isEmpty ? Token.accent : Token.rule)
                )
        }
        .buttonStyle(.plain)
        .disabled(!problems.isEmpty)
    }

    // MARK: - Keeping the draft honest

    private func toggle(_ day: Weekday) {
        var days = draft.days
        if days.contains(day) { days.remove(day) } else { days.insert(day) }

        let was = draft.days
        draft.days = days
        let found = store.problems(with: draft)
        if found.isEmpty {
            problems = []
        } else {
            draft.days = was          // a clashing day is not taken
            problems = found
        }
    }

    /// Reads the pickers into the draft and asks the schedule what is wrong.
    /// Nothing is saved here; the person is only told.
    private func commit() {
        draft.start = Self.time(from: from, calendar: calendar)
        draft.end = Self.time(from: until, calendar: calendar)
        problems = store.problems(with: draft)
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
