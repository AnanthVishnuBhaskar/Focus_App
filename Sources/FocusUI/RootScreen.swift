import SwiftUI
import FocusKit

/// The whole app, as one screen with things presented over it.
///
/// This is what an iOS app target hosts, and what the macOS demo puts inside a
/// phone-shaped frame. It owns the two things a phone owns and a single screen
/// does not: where the chrome goes, and what is on top.
///
/// The form arrives as a sheet from the bottom rather than replacing the day.
/// That is the iPhone pattern for "fill this in and come back", and it keeps the
/// day visible behind it, so cancelling feels like putting something down rather
/// than navigating.
public struct RootScreen: View {

    @ObservedObject private var store: FocusStore

    /// The activity being filled in, if any. Identity matters: a different
    /// activity must get a different form, not the same form with new values
    /// poured into it, or half-typed text survives the change.
    @State private var editing: Activity?

    public init(store: FocusStore) {
        self.store = store
    }

    public var body: some View {
        ZStack {
            Token.ground.ignoresSafeArea()

            VStack(spacing: 0) {
                // On a device the real status bar and home indicator are already
                // there, in the safe area. Drawing ours as well would double
                // them up, so they are the Mac's alone.
                #if !os(iOS)
                StatusBar(time: store.timeNow)
                #endif

                TodayScreen(
                    store: store,
                    open: { editing = $0 },
                    add: { editing = store.newActivity() }
                )

                #if !os(iOS)
                HomeIndicator()
                #endif
            }

            if let activity = editing {
                scrim
                sheet(for: activity)
            }
        }
        .environment(\.colorScheme, .dark)
        .animation(.easeOut(duration: 0.22), value: editing?.id)
    }

    private var scrim: some View {
        Color.black.opacity(0.45)
            .ignoresSafeArea()
            .onTapGesture { editing = nil }
            .transition(.opacity)
    }

    private func sheet(for activity: Activity) -> some View {
        VStack(spacing: 0) {
            // The day stays visible above the sheet, which is how an iPhone
            // shows a modal over a list.
            Spacer(minLength: 54)

            VStack(spacing: 0) {
                grabber

                ActivityScreen(
                    store: store,
                    activity: activity,
                    onSave: { editing = nil },
                    onCancel: { editing = nil },
                    onDelete: {
                        store.remove(activity.id)
                        editing = nil
                    }
                )
                // A fresh form per activity. Without this the view is reused and
                // its @State draft keeps the previous activity's values.
                .id(activity.id)
            }
            .background(Token.ground)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Token.border, lineWidth: 1)
            )
        }
        .transition(.move(edge: .bottom))
    }

    private var grabber: some View {
        RoundedRectangle(cornerRadius: 2.5)
            .fill(Token.border)
            .frame(width: 36, height: 5)
            .padding(.top, 8)
            .padding(.bottom, 2)
    }
}
