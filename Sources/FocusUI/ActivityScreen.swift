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

    /// Nil for an activity that has never been saved: there is nothing to
    /// delete, and Cancel already throws it away.
    private let onDelete: (() -> Void)?

    @State private var draft: Activity
    @State private var problems: [Schedule.Problem] = []

    /// Which wheel is open, if either. One at a time: two drums at once is most
    /// of the form, and an iPhone only ever shows one.
    @State private var openWheel: Field?

    private enum Field { case from, until }

    public init(
        activity: Activity,
        validate: @escaping (Activity) -> [Schedule.Problem],
        save: @escaping (Activity) -> Void,
        onSave: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        self.validate = validate
        self.commitSave = save
        self.onSave = onSave
        self.onCancel = onCancel
        self.onDelete = onDelete
        _draft = State(initialValue: activity)
    }

    /// The common case: a form backed by the store.
    public init(
        store: FocusStore,
        activity: Activity,
        onSave: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        // Only something already in the schedule can be deleted. Asked of a new
        // activity the button would be a second Cancel wearing a red coat.
        let saved = store.schedule.activities.contains { $0.id == activity.id }
        // Captured strongly: the store does not hold the form, so there is no
        // cycle, and the form lives only as long as it is on screen. What it
        // must not do is *observe* the store, which is why it takes functions
        // rather than the object.
        self.init(
            activity: activity,
            validate: { activity in store.problems(with: activity) },
            save: { activity in _ = store.save(activity) },
            onSave: onSave,
            onCancel: onCancel,
            onDelete: saved ? onDelete : nil
        )
    }

    public var body: some View {
        VStack(spacing: 0) {
            ModalBar(
                title: draft.name.isEmpty ? "New activity" : draft.name,
                cancel: onCancel,
                confirm: confirm
            )
            .padding(.horizontal, 16)

            Rectangle().fill(Token.rule).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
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

                    if let onDelete {
                        delete(onDelete)
                    }
                }
                .padding(Token.screenPadding)
            }
            // On a phone the keyboard covers half this form and there was no
            // way to put it away: tapping outside a TextField does not dismiss
            // it in SwiftUI. Dragging the form down now does.
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Token.ground)
        .environment(\.colorScheme, .dark)
        .onAppear { problems = validate(draft) }
        // Two-parameter form: the single-parameter one is deprecated from iOS 17,
        // which the package now asks for.
        .onChange(of: draft.start) { _, _ in problems = validate(draft) }
        .onChange(of: draft.end) { _, _ in problems = validate(draft) }
    }

    /// Save, if the schedule will have it. The form says why when it will not.
    private func confirm() {
        if commit().isEmpty {
            commitSave(draft)
            onSave()
        }
    }

    // MARK: - Parts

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
        VStack(spacing: 0) {
            timeRow("From", draft.start, field: .from)

            if openWheel == .from {
                TimeWheel(time: $draft.start)
                    .padding(.bottom, 6)
            }

            Rectangle().fill(Token.rule).frame(height: 1)

            timeRow("Until", draft.end, field: .until)

            if openWheel == .until {
                TimeWheel(time: $draft.end)
                    .padding(.bottom, 6)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: Token.radius)
                .fill(Token.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Token.radius)
                .stroke(Token.border, lineWidth: 1)
        )
    }

    /// The closed state: a word and a time, the time in the accent colour while
    /// its wheel is open, so it is obvious which drum belongs to which row.
    private func timeRow(
        _ label: String,
        _ time: TimeOfDay,
        field: Field
    ) -> some View {
        Button {
            openWheel = openWheel == field ? nil : field
        } label: {
            HStack {
                Text(label)
                    .font(Token.sans(16))
                    .foregroundStyle(Token.text)

                Spacer(minLength: 12)

                Text(time.spoken)
                    .font(Token.mono(16, .medium))
                    .foregroundStyle(openWheel == field ? Token.accent : Token.textSecondary)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label) \(time.spoken)")
    }

    /// The three repeats worth a shortcut, and what each one means in days.
    ///
    /// Everything else is the chips below. A phone's alarm does the same: a few
    /// named repeats, then the days themselves for anything that is not one of
    /// them. Nothing is stored for the preset -- which one is lit is read back
    /// out of the days, so the two can never disagree.
    private struct Repeat {
        let name: String
        let days: Set<Weekday>
    }

    private static let repeats: [Repeat] = [
        Repeat(name: "Every day", days: Set(Weekday.allCases)),
        Repeat(name: "Weekdays", days: [.monday, .tuesday, .wednesday, .thursday, .friday]),
        Repeat(name: "Weekends", days: [.saturday, .sunday])
    ]

    /// What the current days add up to, said in the person's words rather than
    /// as seven letters they have to read off.
    private var repeatSummary: String {
        if draft.days.isEmpty { return "no days" }
        if let match = Self.repeats.first(where: { $0.days == draft.days }) {
            return match.name.lowercased()
        }
        return draft.days.count == 1 ? "once a week" : "\(draft.days.count) days a week"
    }

    private var days: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("On these days")
                    .font(Token.sans(14))
                    .foregroundStyle(Token.textMuted)

                Spacer(minLength: 8)

                Text(repeatSummary)
                    .font(Token.sans(13))
                    .foregroundStyle(draft.days.isEmpty ? Token.accent : Token.textMuted)
            }

            HStack(spacing: 6) {
                ForEach(Self.repeats, id: \.name) { preset in
                    let on = draft.days == preset.days
                    Button {
                        draft.days = preset.days
                        problems = validate(draft)
                    } label: {
                        Text(preset.name)
                            .font(Token.sans(12))
                            .foregroundStyle(on ? Token.accent : Token.textMuted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background(
                                RoundedRectangle(cornerRadius: Token.radius)
                                    .fill(on ? Token.accent.opacity(0.14) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: Token.radius)
                                    .stroke(on ? Token.accent : Token.rule, lineWidth: 1)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: Token.radius))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? [.isSelected] : [])
                }
            }

            HStack(spacing: 6) {
                ForEach(Weekday.allCases, id: \.self) { day in
                    let on = draft.days.contains(day)
                    Button {
                        toggle(day)
                    } label: {
                        Text(day.initial)
                            .font(Token.mono(12))
                            .foregroundStyle(on ? Token.accent : Token.textMuted)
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
                            .foregroundStyle(on ? Token.accent : Token.textMuted)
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
                .font(Token.sans(13))
                .foregroundStyle(Token.textMuted)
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
                    .foregroundStyle(Token.textMuted)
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
                .font(Token.sans(13))
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The way to remove the activity the screen is leading with, which is not
    /// in the swipeable list below the card and so has no swipe of its own.
    private func delete(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "trash")
                Text("Delete activity")
            }
            .font(Token.sans(16))
            .foregroundStyle(Token.dangerText)
            .frame(maxWidth: .infinity, minHeight: 50)
            .overlay(
                RoundedRectangle(cornerRadius: Token.radius)
                    .stroke(Token.dangerText.opacity(0.4), lineWidth: 1)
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

    /// Asks the schedule what is wrong, and returns the verdict rather than
    /// leaving the caller to read `problems` back: a @State write is not
    /// reliably visible to the same closure that made it.
    ///
    /// It used to copy two Dates into the draft first. The wheels write straight
    /// to the draft, so there is nothing left to gather.
    @discardableResult
    private func commit() -> [Schedule.Problem] {
        let found = validate(draft)
        problems = found
        return found
    }

}
