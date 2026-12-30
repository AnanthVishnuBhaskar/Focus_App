import SwiftUI
import FocusKit

/// The drum an iPhone shows for a time: hour, minute, AM/PM, each column
/// scrolling and snapping to the row under the band.
///
/// Built rather than taken from the system. `DatePicker`'s wheel style is iOS
/// only — on macOS the same view is a stepper field, so there would be nothing
/// to look at on the machine the screens are being judged on. Drawing it means
/// one control to review, and one that obeys the design's own type and colour.
///
/// It binds to `TimeOfDay`, not `Date`. The form used to keep two `Date`s beside
/// the draft and copy them in and out around `Calendar`, which existed only
/// because `DatePicker` speaks `Date`. The wheel speaks hours and minutes, so
/// the draft is now edited where it lies and a whole class of sync bug is gone
/// with the conversion.
public struct TimeWheel: View {

    @Binding private var time: TimeOfDay

    private let rowHeight: CGFloat = 36
    private let rows = 5

    public init(time: Binding<TimeOfDay>) {
        self._time = time
    }

    private var height: CGFloat { rowHeight * CGFloat(rows) }

    public var body: some View {
        // Three equal thirds, with the hour pushed to the right of its column
        // and the minute to the left of the next, so the pair reads as one time
        // across the join and AM/PM sits out to the right. That is how an iPhone
        // sets them out; centring all three spaces them evenly and reads as
        // three separate lists.
        HStack(spacing: 0) {
            column(Array(1...12), selection: hour,
                   align: .trailing, inset: .init(top: 0, leading: 0, bottom: 0, trailing: 10)) {
                "\($0)"
            }
            column(Array(0..<60), selection: minute,
                   align: .leading, inset: .init(top: 0, leading: 10, bottom: 0, trailing: 0)) {
                String(format: "%02d", $0)
            }
            column([0, 1], selection: meridiem, align: .center, inset: .init()) {
                $0 == 0 ? "AM" : "PM"
            }
        }
        .frame(height: height)
        .background(band)
        // The drum falls away at the edges. Without it the columns look like
        // three lists that happen to be short.
        .mask(fade)
    }

    // MARK: - One column

    private func column(
        _ values: [Int],
        selection: Binding<Int?>,
        align: Alignment,
        inset: EdgeInsets,
        label: @escaping (Int) -> String
    ) -> some View {
        ScrollView(.vertical) {
            // Not lazy. Sixty short rows cost nothing to build, and a lazy stack
            // has to guess at the size of what it has not made yet, which is
            // what scroll position is measured against.
            VStack(spacing: 0) {
                ForEach(values, id: \.self) { value in
                    Text(label(value))
                        .font(Token.mono(20, .medium))
                        .foregroundStyle(
                            value == selection.wrappedValue ? Token.text : Token.textMuted
                        )
                        .frame(height: rowHeight)
                        .padding(inset)
                        .frame(maxWidth: .infinity, alignment: align)
                        .id(value)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: selection, anchor: .center)
        // Half the drum above and below, so the first and last values can reach
        // the band in the middle instead of stopping at the edge.
        .contentMargins(.vertical, (height - rowHeight) / 2, for: .scrollContent)
        .frame(maxWidth: .infinity)
    }

    private var band: some View {
        RoundedRectangle(cornerRadius: Token.radius)
            .fill(Token.surface)
            .frame(height: rowHeight)
    }

    private var fade: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0), location: 0),
                .init(color: .black, location: 0.26),
                .init(color: .black, location: 0.74),
                .init(color: .black.opacity(0), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // MARK: - The three parts of a time

    /// Each column reads one part of the time and writes it back, leaving the
    /// others alone. Optional because that is what scroll position reports: nil
    /// while a column is between rows.

    private var hour: Binding<Int?> {
        Binding(
            get: { time.hour % 12 == 0 ? 12 : time.hour % 12 },
            set: { chosen in
                guard let chosen else { return }
                let afternoon = time.hour >= 12
                time = TimeOfDay(
                    hour: (chosen % 12) + (afternoon ? 12 : 0),
                    minute: time.minute
                )
            }
        )
    }

    private var minute: Binding<Int?> {
        Binding(
            get: { time.minute },
            set: { chosen in
                guard let chosen else { return }
                time = TimeOfDay(hour: time.hour, minute: chosen)
            }
        )
    }

    private var meridiem: Binding<Int?> {
        Binding(
            get: { time.hour >= 12 ? 1 : 0 },
            set: { chosen in
                guard let chosen else { return }
                time = TimeOfDay(
                    hour: (time.hour % 12) + (chosen == 1 ? 12 : 0),
                    minute: time.minute
                )
            }
        )
    }
}
