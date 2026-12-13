import SwiftUI
import Combine
import FocusCore
import FocusUI

/// A desk-side look at every surface, so they can be judged before there is an
/// iOS app to put them in. `swift run FocusDemo` on a Mac.
///
/// Scaffolding, not product: delete it once the real app target can show the
/// same screens.
@main
struct FocusDemoApp: App {
    var body: some Scene {
        WindowGroup("Focus — screens") {
            DemoView()
        }
        .defaultSize(width: 1340, height: 1020)
    }
}

struct DemoView: View {
    @State private var elapsed = 0
    @State private var running = false

    private let tick = Timer.publish(every: 0.11, on: .main, in: .common).autoconnect()
    private let samples = sampleHeldSession()

    private var verdict: SessionVerdict {
        CompletionRule.classify(samples: samples, shieldBypassed: false, windowMinutes: 60)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                group("In the app") {
                    PhoneFrame("Today") { TodayScreen() }
                    PhoneFrame("Declare") { DeclareScreen() }
                    PhoneFrame("The window") { WindowScreen(elapsed: elapsed) }
                    PhoneFrame("Close") { CloseScreen(verdict: verdict, samples: samples) }
                    PhoneFrame("History") {
                        HistoryScreen(
                            nights: sampleNights(),
                            patterns: samplePatterns(),
                            suggestion: "Thursday at seven hasn't worked since October. Half eight looks better."
                        )
                    }
                }

                group("Drawn by iOS, not by us") {
                    PhoneFrame("Nudge") {
                        NotificationPreview(copy: .nudge(minutesOut: 25, startsAt: "seven"))
                    }
                    PhoneFrame("Move offer") {
                        NotificationPreview(
                            copy: .moveOffer(
                                proposed: "20:00",
                                reason: "You're 40 minutes out, and you usually need a quarter of an hour to settle. Eight works most Wednesdays."
                            ),
                            clock: "18:48"
                        )
                    }
                    PhoneFrame("Shield") {
                        ShieldPreview(
                            copy: .forApp(named: "Instagram", keptMinutes: elapsed, endsAt: "eight")
                        )
                    }
                }

                HStack(spacing: 14) {
                    Button(running ? "Pause the hour" : "Run the hour") { running.toggle() }
                    Button("Reset") {
                        running = false
                        elapsed = 0
                    }
                    Text("minute \(elapsed) of 60 — the band is the completion rule, drawn")
                        .font(Token.mono(12))
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 8)
            }
            .padding(28)
        }
        .onReceive(tick) { _ in
            guard running else { return }
            if elapsed >= 60 { running = false } else { elapsed += 1 }
        }
    }

    private func group<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(Token.sans(15, .medium))
                .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 24) {
                content()
            }
        }
    }
}

/// A phone-sized window with its name above it.
struct PhoneFrame<Content: View>: View {
    private let title: String
    private let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(Token.sans(13, .medium))
                .foregroundStyle(.secondary)
            content
                .frame(width: 390, height: 844)
                .clipShape(RoundedRectangle(cornerRadius: 28))
                .overlay(
                    RoundedRectangle(cornerRadius: 28)
                        .stroke(Token.border, lineWidth: 1)
                )
        }
    }
}
