import SwiftUI
import FocusKit

/// The home screen: what is happening, or about to.
///
/// It used to be a flat list of the day, every row weighted the same, with the
/// thing that actually mattered sitting wherever the clock put it. The question
/// this screen exists to answer is "what is next, and how long have I got" — so
/// that is what it leads with, at a size you can read from across a room, and
/// the rest of the day is a quieter list underneath.
///
/// No band on the day's rows. A session that has not run has nothing to draw,
/// and an empty one says nothing while taking the space of something that would.
public struct TodayScreen: View {

    @ObservedObject private var store: FocusStore
    private let open: (Activity) -> Void
    private let add: () -> Void

    /// Which row is swiped open, if any. Held here rather than in each row so
    /// that opening one closes the last, which is what a list does.
    @State private var openRow: Activity.ID?

    public init(
        store: FocusStore,
        open: @escaping (Activity) -> Void,
        add: @escaping () -> Void
    ) {
        self.store = store
        self.open = open
        self.add = add
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NavBar(title: store.today.name, subtitle: count) {
                AddButton(action: add)
            }
            .padding(.horizontal, Token.screenPadding)
            .padding(.top, 10)
            .padding(.bottom, 20)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    lead
                    rest
                    otherDays
                    yesterday
                }
                .padding(.horizontal, Token.screenPadding)
                .padding(.bottom, Token.screenPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Token.ground)
        .environment(\.colorScheme, .dark)
    }

    /// Every section gets the same rule and label. They were three different
    /// weights of nothing before, so the screen read as one long list rather
    /// than as what is next, what else is on, and how yesterday went.
    private func sectionHeader(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(Token.rule)
                .frame(height: 1)
                .padding(.bottom, 14)

            Text(title)
                .font(Token.sans(14, .medium))
                .foregroundStyle(Token.textMuted)
                .padding(.leading, 12)
                .padding(.bottom, 8)
        }
    }

    private var count: String {
        let n = store.todaysActivities.count
        if n == 0 { return "nothing today" }
        return n == 1 ? "1 activity" : "\(n) activities"
    }

    // MARK: - The thing that matters

    private var lead: some View {
        VStack(alignment: .leading, spacing: 10) {
            leadContent
            nextSpeaks
        }
    }

    /// When the phone will next say something, under whatever the card shows.
    ///
    /// Named only when it is not the activity in the card: an activity further
    /// out with a long lead can be reminded first, and in that case saying which
    /// one is the whole point of the line.
    @ViewBuilder
    private var nextSpeaks: some View {
        if let next = store.nextReminder {
            let away = FocusStore.spokenGap(minutes: next.minutesAway)
            // Named only when it is not the activity on the card, where it would
            // just be the card's own name said twice.
            Text(next.activityID == store.upNext?.id
                 ? "Next reminder in \(away)."
                 : "Next reminder in \(away), for \(next.name).")
                .font(Token.sans(13))
                .foregroundStyle(Token.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
        }
    }

    @ViewBuilder
    private var leadContent: some View {
        if let next = store.upNext {
            Button { open(next) } label: {
                hero(for: next)
            }
            .buttonStyle(.plain)
        } else if store.todaysActivities.isEmpty {
            emptyDay
        } else {
            dayBehindYou
        }
    }

    private func hero(for activity: Activity) -> some View {
        let standing = store.position(of: activity)

        return VStack(alignment: .leading, spacing: 0) {
            Text(activity.name)
                .font(Token.sans(23, .semibold))
                .foregroundStyle(Token.text)

            Text(window(of: activity))
                .font(Token.mono(13))
                .foregroundStyle(Token.textSecondary)
                .padding(.top, 5)

            // The one place this screen raises its voice. A countdown is a
            // quantity, so it is set in the monospaced face like every other
            // number here, which also keeps it from jittering as it counts down.
            Text(clockFace(standing))
                .font(Token.mono(38, .medium))
                .foregroundStyle(Token.accent)
                .padding(.top, 18)

            Text(caption(standing))
                .font(Token.sans(14))
                .foregroundStyle(Token.textMuted)
                .padding(.top, 2)

            Text(terms(of: activity, standing: standing))
                .font(Token.sans(13))
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Token.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(standing.isRunning ? Token.accent.opacity(0.5) : Token.border,
                        lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func window(of activity: Activity) -> String {
        "\(activity.start.spoken) – \(activity.end.spoken), \(activity.durationMinutes) min"
    }

    private func clockFace(_ standing: Standing) -> String {
        switch standing {
        case .running(let left): return FocusStore.spoken(minutes: left)
        case .coming(let away): return FocusStore.spoken(minutes: away)
        case .done, .unplaced: return "—"
        }
    }

    private func caption(_ standing: Standing) -> String {
        switch standing {
        case .running: return "left to run"
        case .coming: return "until it starts"
        case .done, .unplaced: return "done"
        }
    }

    /// What the person agreed to, said back to them: how many apps go away, and
    /// when they will be told. Both are the whole product, so the card says
    /// them rather than making the form the only place they appear.
    private func terms(of activity: Activity, standing: Standing) -> String {
        let apps: String
        switch activity.shieldedApps.count {
        case 0: apps = "Nothing is put away"
        case 1: apps = standing.isRunning ? "1 app is away" : "1 app goes away"
        case let n: apps = standing.isRunning ? "\(n) apps are away" : "\(n) apps go away"
        }

        // When the phone speaks is said once, on the line under this card, and
        // not here as well. The card is about the session.
        return "\(apps)."
    }

    private var emptyDay: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nothing set for \(store.today.name.lowercased()).")
                .font(Token.sans(17))
                .foregroundStyle(Token.text)

            Text("Declare an activity and the phone will remind you, put the apps you name out of reach while it runs, and tell you afterwards how it went.")
                .font(Token.sans(14))
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }

    private var dayBehindYou: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("That's the day.")
                .font(Token.sans(17))
                .foregroundStyle(Token.text)

            Text("Nothing else is set for \(store.today.name.lowercased()).")
                .font(Token.sans(14))
                .foregroundStyle(Token.textMuted)
        }
        .padding(.vertical, 4)
    }

    // MARK: - The rest of the day

    @ViewBuilder
    private var rest: some View {
        let others = store.todaysActivities.filter { $0.id != store.upNext?.id }

        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                sectionHeader("Also today")

                ForEach(others) { activity in
                    SwipeToDelete(
                        isOpen: openRow == activity.id,
                        setOpen: { openRow = $0 ? activity.id : nil },
                        remove: {
                            openRow = nil
                            store.remove(activity.id)
                        },
                        tap: { open(activity) }
                    ) {
                        ActivityRow(
                            activity: activity,
                            standing: store.standing(of: activity)
                        )
                    }
                }
            }
        }
    }

    // MARK: - The rest of the week

    /// Everything that does not run today.
    ///
    /// Without this an activity declared for another day was not merely hidden,
    /// it was unreachable: Today is the only screen, so the only way back to an
    /// activity was for it to happen to run today. You could declare a thing on
    /// Monday and never see it again. Today still means today — the schedule
    /// just has to be visible from somewhere.
    @ViewBuilder
    private var otherDays: some View {
        let others = store.schedule.activities
            .filter { !$0.days.contains(store.today) }
            .sorted { $0.start < $1.start }

        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                sectionHeader("Other days")

                ForEach(others) { activity in
                    SwipeToDelete(
                        isOpen: openRow == activity.id,
                        setOpen: { openRow = $0 ? activity.id : nil },
                        remove: {
                            openRow = nil
                            store.remove(activity.id)
                        },
                        tap: { open(activity) }
                    ) {
                        ScheduleRow(activity: activity)
                    }
                }
            }
        }
    }

    // MARK: - Yesterday

    @ViewBuilder
    private var yesterday: some View {
        if !store.yesterdaysSessions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader("Yesterday")

                ForEach(store.yesterdaysSessions) { session in
                    HStack(spacing: 12) {
                        Text(session.activityName)
                            .font(Token.sans(13))
                            .foregroundStyle(Token.textSecondary)
                            .frame(width: 64, alignment: .leading)
                            .lineLimit(1)

                        SessionBand(record: session, height: 11)
                            .opacity(0.72)

                        Text("\(session.percentage)%")
                            .font(Token.mono(13, .medium))
                            .foregroundStyle(session.held ? Token.textSecondary : Token.textMuted)
                            .frame(width: 42, alignment: .trailing)
                    }
                    .padding(.horizontal, 12)
                }

                // Only said when there is something to explain. A clean day
                // needs no caption, and a permanent one is noise.
                if store.yesterdaysSessions.contains(where: { $0.keptMinutes < $0.usableMinutes }) {
                    Text("Dark means you opened something you'd put away.")
                        .font(Token.sans(12))
                        .foregroundStyle(Token.textMuted)
                        .padding(.horizontal, 12)
                        .padding(.top, 2)
                }
            }
        }
    }
}

private extension Standing {
    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }
}

/// One row of the quieter list: the time, the name, and where it sits.
///
/// One line, not two. The second line carried the lead time and the app count in
/// 11pt monospaced `textFaint`, which is about two to one against this
/// background — present in the layout and not readable on a phone. What it said
/// now belongs to the card at the top, where there is room to say it plainly.
struct ActivityRow: View {

    let activity: Activity
    let standing: String?

    var body: some View {
        HStack(spacing: 14) {
            Text(activity.start.spoken)
                .font(Token.mono(14))
                .foregroundStyle(Token.textSecondary)
                .frame(width: 74, alignment: .leading)

            Text(activity.name)
                .font(Token.sans(16))
                .foregroundStyle(Token.text)

            Spacer(minLength: 8)

            if let standing {
                Text(standing)
                    .font(Token.sans(13))
                    .foregroundStyle(standing == "now" ? Token.accent : Token.textMuted)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Token.radius)
                .fill(standing == "now" ? Token.surface : Color.clear)
        )
        // Only the running row has a filled background, and a clear fill catches
        // nothing: without this, tapping an upcoming activity worked on the text
        // and nowhere else.
        .contentShape(RoundedRectangle(cornerRadius: Token.radius))
        .opacity(standing == "done" ? 0.45 : 1)
    }
}

/// A row for an activity that does not run today: when it starts, what it is,
/// and which days it runs on — because "7:00 AM  Yoga" with no days is the same
/// row whether it runs on Mondays or every day of the week.
struct ScheduleRow: View {

    let activity: Activity

    var body: some View {
        HStack(spacing: 14) {
            Text(activity.start.spoken)
                .font(Token.mono(14))
                .foregroundStyle(Token.textSecondary)
                .frame(width: 74, alignment: .leading)

            Text(activity.name)
                .font(Token.sans(16))
                .foregroundStyle(Token.text)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(activity.days.said)
                .font(Token.sans(13))
                .foregroundStyle(Token.textMuted)
                .lineLimit(1)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(RoundedRectangle(cornerRadius: Token.radius))
    }
}
