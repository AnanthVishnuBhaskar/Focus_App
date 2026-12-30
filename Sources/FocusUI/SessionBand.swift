import SwiftUI
import FocusKit

/// A session as one tick a minute, lit where the apps were left alone.
///
/// The app's one recurring object: empty before a session starts, filling while
/// it runs, a finished record afterwards, stacked in History. It is not
/// decoration — it is the completion rule drawn, so what you see is what the
/// session is scored on.
///
/// It was sixty ticks when every window was an hour. Sessions now carry their
/// own length, so it takes one.
public struct SessionBand: View {

    private let lit: Set<Int>
    private let total: Int
    private let height: CGFloat

    public init(lit: Set<Int>, total: Int, height: CGFloat) {
        self.lit = lit
        self.total = max(1, total)
        self.height = height
    }

    /// A session in progress: the first `elapsed` minutes are lit.
    public init(elapsed: Int, total: Int, height: CGFloat) {
        self.init(lit: Set(0..<max(0, min(total, elapsed))), total: total, height: height)
    }

    /// A finished session, from what was actually recorded.
    public init(record: SessionRecord, height: CGFloat) {
        let kept = record.minutes
            .filter { !$0.shieldedAppInFront && !$0.unknown }
            .map(\.offset)
        self.init(lit: Set(kept), total: record.plannedMinutes, height: height)
    }

    /// Below 40pt the gaps would be sub-pixel, and adjacent lit minutes read
    /// better as one run than as a grey mush.
    private var spacing: CGFloat { height >= 40 ? 1.5 : 0 }

    public var body: some View {
        HStack(spacing: spacing) {
            ForEach(0..<total, id: \.self) { minute in
                Rectangle()
                    .fill(lit.contains(minute) ? Token.accent : Token.rule)
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("The session")
        .accessibilityValue("\(lit.count) of \(total) minutes kept")
    }
}

/// The start and end marks that sit under a band.
public struct SessionBandAxis: View {
    private let leading: String
    private let trailing: String

    public init(_ leading: String, _ trailing: String) {
        self.leading = leading
        self.trailing = trailing
    }

    public var body: some View {
        HStack {
            Text(leading)
            Spacer()
            Text(trailing)
        }
        .font(Token.mono(12))
        .foregroundStyle(Token.textMuted)
    }
}
