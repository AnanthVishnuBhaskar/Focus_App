import SwiftUI
import Combine
import FocusCore
import FocusUI

/// A desk-side look at the screens, so they can be judged before there is an
/// iOS app to put them in. `swift run FocusDemo` on a Mac.
///
/// This is scaffolding, not product: it exists to make the design visible and
/// should be deleted once the real app target can show the same screens.
@main
struct FocusDemoApp: App {
    var body: some Scene {
        WindowGroup("Focus — screens") {
            DemoView()
        }
        .defaultSize(width: 1300, height: 960)
    }
}

struct DemoView: View {
    @State private var elapsed = 0
    @State private var running = false

    private let tick = Timer.publish(every: 0.11, on: .main, in: .common).autoconnect()
    private let samples = sampleHeldSession()

    private var verdict: SessionVerdict {
        CompletionRule.classify(
            samples: samples, shieldBypassed: false, windowMinutes: 60
        )
    }

    var body: some View {
        VStack(spacing: 22) {
            HStack(spacing: 28) {
                PhoneFrame("Today") { TodayScreen() }
                PhoneFrame("The window") { WindowScreen(elapsed: elapsed) }
                PhoneFrame("Close") {
                    CloseScreen(verdict: verdict, samples: samples)
                }
            }

            HStack(spacing: 14) {
                Button(running ? "Pause the hour" : "Run the hour") {
                    running.toggle()
                }
                Button("Reset") {
                    running = false
                    elapsed = 0
                }
                Text("minute \(elapsed) of 60 — the band is the completion rule, drawn")
                    .font(Token.mono(12))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(tick) { _ in
            guard running else { return }
            if elapsed >= 60 {
                running = false
            } else {
                elapsed += 1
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
