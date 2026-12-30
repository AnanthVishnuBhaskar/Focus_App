import SwiftUI

/// A row that slides left to show a delete button behind it.
///
/// Built rather than taken from `List` and `.swipeActions`. A `List` brings its
/// own background, insets and separators, all of which would have to be turned
/// off one by one to get back to the rows this screen already has — and on macOS
/// its swipe is a trackpad gesture only, so a mouse could not reach delete at
/// all on the machine these screens are being reviewed on. A drag gesture is a
/// drag gesture on both.
///
/// Revealing does not delete. The button has to be pressed. Full-swipe-to-delete
/// is the one part of the iOS gesture left out on purpose: an activity carries a
/// schedule and a lead time someone typed, and there is no undo here yet.
struct SwipeToDelete<Content: View>: View {

    private let isOpen: Bool
    private let setOpen: (Bool) -> Void
    private let remove: () -> Void
    private let tap: () -> Void
    private let content: Content

    /// Live finger movement. The settled position is `isOpen`, which the parent
    /// holds so that only one row in the list can be open at a time.
    @State private var drag: CGFloat = 0

    private let reveal: CGFloat = 84

    init(
        isOpen: Bool,
        setOpen: @escaping (Bool) -> Void,
        remove: @escaping () -> Void,
        tap: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.isOpen = isOpen
        self.setOpen = setOpen
        self.remove = remove
        self.tap = tap
        self.content = content()
    }

    private var offset: CGFloat {
        min(0, max(-reveal, (isOpen ? -reveal : 0) + drag))
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            deleteButton
                // Nothing to press until the row has actually moved, so a
                // closed row cannot have its delete tapped through the content.
                .opacity(offset < -1 ? 1 : 0)
                .allowsHitTesting(offset < -1)

            content
                // The row is transparent unless it is the running one, and the
                // delete button sits behind it: without something opaque here
                // the red shows through a row that has not been swiped.
                .background(Token.ground)
                .offset(x: offset)
                .contentShape(Rectangle())
                .onTapGesture {
                    if isOpen { setOpen(false) } else { tap() }
                }
                // Simultaneous, not exclusive: the day scrolls, and a gesture
                // that claimed the whole row would stop it.
                .simultaneousGesture(swipe)
        }
        .clipShape(RoundedRectangle(cornerRadius: Token.radius))
        .animation(.easeOut(duration: 0.18), value: isOpen)
    }

    private var deleteButton: some View {
        Button(action: remove) {
            Image(systemName: "trash")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Token.text)
                .frame(width: reveal)
                .frame(maxHeight: .infinity)
                .background(Token.danger)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Delete")
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                // A drag that is mostly vertical belongs to the scroll view, not
                // to this row.
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                drag = value.translation.width
            }
            .onEnded { _ in
                let settled = offset
                drag = 0
                setOpen(settled < -reveal / 2)
            }
    }
}
