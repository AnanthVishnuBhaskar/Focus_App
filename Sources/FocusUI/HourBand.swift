import SwiftUI
import FocusCore

/// An hour as sixty minute-ticks, lit where the declared conditions held.
///
/// The app's one recurring object: unlit before a window starts, filling while
/// it runs, finished at the close, stacked in History. It is not decoration —
/// it is `CompletionRule`'s arithmetic drawn, so what you see is what the
/// session will be scored on.
///
/// Tick gaps vanish below 40pt. At that size the gaps would be sub-pixel, and
/// adjacent lit minutes read better as one continuous run than as a grey mush.
public struct HourBand: View {

    private let lit: Set<Int>
    private let height: CGFloat

    /// The minutes that counted, out of sixty.
    public init(lit: Set<Int>, height: CGFloat) {
        self.lit = lit
        self.height = height
    }

    /// A window in progress: the first `elapsed` minutes are lit.
    public init(elapsed: Int, height: CGFloat) {
        self.init(lit: Set(0..<max(0, min(60, elapsed))), height: height)
    }

    /// A finished session, from the samples the completion rule scored.
    public init(samples: [ContextSample], windowMinutes: Int = 60, height: CGFloat) {
        let kept = samples
            .filter { $0.offsetMin >= 0 && $0.offsetMin < windowMinutes }
            .filter { $0.atDeclaredPlace && !$0.shieldedAppForeground && !$0.unknown }
            .map(\.offsetMin)
        self.init(lit: Set(kept), height: height)
    }

    private var spacing: CGFloat { height >= 40 ? 1.5 : 0 }

    public var body: some View {
        HStack(spacing: spacing) {
            ForEach(0..<60, id: \.self) { minute in
                Rectangle()
                    .fill(lit.contains(minute) ? Token.accent : Token.rule)
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("The hour")
        .accessibilityValue("\(lit.count) of 60 minutes kept")
    }
}

/// The 19:00 / 20:00 marks that sit under a band.
public struct HourBandAxis: View {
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
        .font(Token.mono(11))
        .foregroundStyle(Token.textDim)
    }
}

#Preview("Bands") {
    VStack(alignment: .leading, spacing: 28) {
        HourBand(lit: [], height: 46)
        HourBand(elapsed: 22, height: 46)
        HourBand(lit: Set(0..<60).subtracting([30, 31]), height: 78)
        HourBand(lit: Set(0..<26), height: 18)
    }
    .padding(Token.screenPadding)
    .background(Token.ground)
}
