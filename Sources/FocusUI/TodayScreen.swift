import SwiftUI
import FocusKit

/// The day, as a list of what you said you would do.
///
/// No band on today's rows. A session that has not run has nothing to draw, and
/// an empty one says nothing while taking the space of something that would.
public struct TodayScreen: View {

    @ObservedObject private var store: FocusStore
    private let open: (Activity) -> Void
    private let add: () -> Void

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
        VStack(alignment: .leading, spacing: 18) {
            header

            if store.todaysActivities.isEmpty {
                nothingToday
            } else {
                VStack(spacing: 10) {
                    ForEach(store.todaysActivities) { activity in
                        Button { open(activity) } label: {
                            ActivityRow(
                                activity: activity,
                                standing: store.standing(of: activity)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !store.yesterdaysSessions.isEmpty {
                Rectangle().fill(Token.rule).frame(height: 1)
                yesterday
            }

            Spacer(minLength: 0)

            Button(action: add) {
                Text("Add an activity")
                    .font(Token.sans(15))
                    .foregroundStyle(Token.text)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .overlay(
                        RoundedRectangle(cornerRadius: Token.radius)
                            .stroke(Token.border, lineWidth: 1)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: Token.radius))
            }
            .buttonStyle(.plain)
        }
        .padding(Token.screenPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Token.ground)
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(store.today.name)
                .font(Token.sans(30, .semibold))
                .foregroundStyle(Token.text)
            Spacer()
            Text(count)
                .font(Token.sans(14))
                .foregroundStyle(Token.textMuted)
        }
    }

    private var count: String {
        let n = store.todaysActivities.count
        if n == 0 { return "nothing today" }
        return n == 1 ? "1 activity" : "\(n) activities"
    }

    private var nothingToday: some View {
        Text("Nothing set for today.")
            .font(Token.sans(15))
            .foregroundStyle(Token.textDim)
            .padding(.vertical, 8)
    }

    private var yesterday: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Yesterday")
                .font(Token.sans(14, .medium))
                .foregroundStyle(Token.textMuted)

            ForEach(store.yesterdaysSessions) { session in
                HStack(spacing: 12) {
                    Text(session.activityName)
                        .font(Token.mono(11))
                        .foregroundStyle(Token.textDim)
                        .frame(width: 56, alignment: .leading)
                        .lineLimit(1)

                    SessionBand(record: session, height: 14)

                    Text("\(session.percentage)%")
                        .font(Token.mono(11))
                        .foregroundStyle(session.held ? Token.textMuted : Token.textDim)
                        .frame(width: 38, alignment: .trailing)
                }
            }

            // Only said when there is something to explain. A clean day needs
            // no caption, and a permanent one is noise.
            if store.yesterdaysSessions.contains(where: { $0.keptMinutes < $0.usableMinutes }) {
                Text("Dark means you opened something you'd put away.")
                    .font(Token.mono(11))
                    .foregroundStyle(Token.textFaint)
                    .padding(.top, 2)
            }
        }
    }
}

/// One row of the day: the time, then everything else.
///
/// A grid rather than a stack with a margin, so the second line cannot drift
/// out of line with the name above it when the time's width changes.
struct ActivityRow: View {
    let activity: Activity
    let standing: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) {
            Text(activity.start.spoken)
                .font(Token.mono(12))
                .foregroundStyle(Token.textDim)
                .frame(width: 68, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 11) {
                    Text(activity.name)
                        .font(Token.sans(16))
                        .foregroundStyle(Token.text)
                    Spacer(minLength: 0)
                    if let standing {
                        Text(standing)
                            .font(Token.sans(12))
                            .foregroundStyle(standing == "now" ? Token.accent : Token.textDim)
                    }
                }

                Text(summary)
                    .font(Token.mono(11))
                    .foregroundStyle(Token.textFaint)
            }
        }
        .padding(.vertical, 14)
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
        .opacity(standing == "done" ? 0.5 : 1)
    }

    private var summary: String {
        var parts = ["\(activity.durationMinutes) min"]
        parts.append(activity.leadMinutes == 0 ? "no warning" : "\(spokenLead) before")
        parts.append(activity.shieldedApps.count == 1
            ? "1 app"
            : "\(activity.shieldedApps.count) apps")
        return parts.joined(separator: "  ·  ")
    }

    private var spokenLead: String {
        switch activity.leadMinutes {
        case ..<60: return "\(activity.leadMinutes) minutes"
        case 60: return "an hour"
        case 120: return "two hours"
        default: return "\(activity.leadMinutes / 60) hours"
        }
    }
}
