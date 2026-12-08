import SwiftUI
import MemoriKit

// Controls shared by every swipe screen (deck, trash restore).

/// Shared header for swipe screens: back · title (+ month) + "done/total · % · counts" · undo.
struct SwipeHeader: View {
    let title: String
    let done: Int
    let total: Int
    let canUndo: Bool
    var backID = "deck.back"
    var undoID = "undoButton"
    /// Optional category name above the title; tappable to flip the date order when `sortAscending` is set.
    var category: String? = nil
    var sortAscending: Bool? = nil
    var onToggleSort: () -> Void = {}
    let onBack: () -> Void
    let onUndo: () -> Void
    /// Extra top-right button shown left of Undo (e.g. Redo once the deck is cleared).
    var accessory: AnyView? = nil
    /// When the top photo was taken, shown as "March 2021" under the title.
    var date: Date? = nil
    /// This session's let-go / kept counts, appended to the progress line once above zero.
    var counts: (deleted: Int, kept: Int)? = nil
    /// Space marked for deletion this session, shown as a tappable "🗑 size" after the progress.
    var trash: TrashPill? = nil
    @Environment(\.theme) private var theme

    private var percent: Int { total == 0 ? 100 : done * 100 / total }

    var body: some View {
        // The title block sets the bar's height (three rows), so it never grows up into the status bar;
        // the round buttons sit on top of it, vertically centred.
        titleBlock
            .padding(.horizontal, accessory == nil ? 60 : 112)
            .frame(maxWidth: .infinity)
            .overlay {
                HStack {
                    circleButton("chevron.left", id: backID, action: onBack)
                    Spacer()
                    if let accessory { accessory }
                    circleButton("arrow.counterclockwise", id: undoID, action: onUndo)
                        .disabled(!canUndo)
                        .opacity(canUndo ? 1 : 0.4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
    }

    /// Row 1: CATEGORY · MONTH YEAR. Row 2: title. Row 3: progress, trash, counts.
    private var titleBlock: some View {
        VStack(spacing: 2) {
            if category != nil || date != nil {
                HStack(spacing: 0) {
                    if let category {
                        Button(action: onToggleSort) {
                            HStack(spacing: 3) {
                                Text(category.uppercased()).lineLimit(1)
                                if let asc = sortAscending {
                                    Image(systemName: asc ? "arrow.up" : "arrow.down")
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(sortAscending == nil)
                        .accessibilityIdentifier("deck.sortToggle")
                        .accessibilityHint(sortAscending == nil ? "" : "Flip between newest and oldest first")
                    }
                    if let date {
                        if category != nil { Text(" · ") }
                        Text(date, format: .dateTime.month(.wide).year().locale(.appEnglish))
                            .textCase(.uppercase)
                            .lineLimit(1)
                    }
                }
                .font(.caption2.weight(.semibold))
                .tracking(1)
                .foregroundStyle(theme.secondary)
                .minimumScaleFactor(0.8)
            }
            Text(title)
                .font(theme.headline(.headline).weight(.bold))
                .foregroundStyle(theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            HStack(spacing: 0) {
                Text("\(done)/\(total) · \(percent)%")
                    .foregroundStyle(theme.secondary)
                    .contentTransition(.numericText(value: Double(done)))
                if let trash { trashPill(trash) }
                // Separate texts so UI tests (and VoiceOver) can read each count.
                if let counts, counts.deleted > 0 {
                    Text(" · \(counts.deleted)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(theme.deleteTint)
                        .accessibilityLabel("\(counts.deleted) deleted")
                        .accessibilityIdentifier("tally.deleted")
                }
                if let counts, counts.kept > 0 {
                    Text(" · \(counts.kept)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(theme.keepTint)
                        .accessibilityLabel("\(counts.kept) kept")
                        .accessibilityIdentifier("tally.kept")
                }
            }
            .font(.subheadline.monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .animation(.snappy, value: done)
    }

    struct TrashPill {
        let bytes: Int64
        let enabled: Bool
        /// Opens the delete review.
        let onTap: () -> Void
    }

    private func trashPill(_ pill: TrashPill) -> some View {
        HStack(spacing: 0) {
            Text(" · ").foregroundStyle(theme.secondary)
            TrashPillButton(pill: pill)
        }
    }

    private func circleButton(_ symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Self.circleIcon(symbol) }
            .buttonStyle(.plain)
            .accessibilityIdentifier(id)
    }

    static func circleIcon(_ symbol: String) -> some View {
        CircleIcon(symbol: symbol)
    }
}

/// A round top-bar button face in the theme's ink.
private struct CircleIcon: View {
    let symbol: String
    @Environment(\.theme) private var theme

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(theme.text)
            .frame(width: 44, height: 44)
            .background(theme.text.opacity(0.08), in: Circle())
    }
}

/// Icon and title with a small gap, for inline pills.
/// "🗑 2.8 MB": this session's space marked for deletion; tap to review. Font comes from the caller.
struct TrashPillButton: View {
    let pill: SwipeHeader.TrashPill
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: pill.onTap) {
            Label(pill.bytes == 0 ? "0 KB" : Bytes.format(pill.bytes), systemImage: "trash")
                .labelStyle(TightLabelStyle())
                .foregroundStyle(theme.deleteTint)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(theme.deleteTint.opacity(0.15), in: Capsule())
                .contentTransition(.numericText())
                .animation(.snappy, value: pill.bytes)
        }
        .buttonStyle(.plain)
        .disabled(!pill.enabled)
        .accessibilityIdentifier("session.deletedSize")
        .accessibilityHint("Review and confirm deleting")
    }
}

private struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon; configuration.title }
    }
}

/// Bottom controls for Trash's restore swipe: left button · left count · proportion bar · right count · right button.
/// (The photo deck uses `DeckActionBar`.)
struct TallyBar: View {
    let deleted: Int
    let kept: Int
    var symbols: (left: String, right: String) = ("xmark", "checkmark")
    var ids: (left: String, right: String) = ("deleteButton", "keepButton")
    var labels: (left: String, right: String) = ("Delete", "Keep")
    /// How the counts read to VoiceOver, e.g. "3 deleted".
    var countNames: (left: String, right: String) = ("deleted", "kept")
    let onDelete: () -> Void
    let onKeep: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        let total = deleted + kept
        HStack(spacing: 10) {
            decisionButton(symbols.left, tint: theme.deleteTint, id: ids.left, label: labels.left, action: onDelete)
            Text("\(deleted)").foregroundStyle(theme.deleteTint)
                .frame(minWidth: 22, alignment: .trailing)
                .accessibilityLabel("\(deleted) \(countNames.left)")
                .accessibilityIdentifier("tally.deleted")
            GeometryReader { geo in
                HStack(spacing: 0) {
                    if total == 0 {
                        Capsule().fill(theme.text.opacity(0.1))
                    } else {
                        Rectangle().fill(theme.deleteTint)
                            .frame(width: geo.size.width * CGFloat(deleted) / CGFloat(total))
                        Rectangle().fill(theme.keepTint)
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 8)
            .accessibilityElement()
            .accessibilityIdentifier("tally.bar")
            Text("\(kept)").foregroundStyle(theme.keepTint)
                .frame(minWidth: 22, alignment: .leading)
                .accessibilityLabel("\(kept) \(countNames.right)")
                .accessibilityIdentifier("tally.kept")
            decisionButton(symbols.right, tint: theme.keepTint, id: ids.right, label: labels.right, action: onKeep)
        }
        .font(.subheadline.bold().monospacedDigit())
        .contentTransition(.numericText())
        .animation(.snappy, value: total)
        .padding(.horizontal, 20)
    }

    private func decisionButton(_ symbol: String, tint: Color, id: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 48, height: 48)
                .background(tint.opacity(0.18), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityLabel(label)
    }
}
