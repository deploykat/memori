import SwiftUI
import MemoriKit

/// Something that can be swiped through again.
enum RedoTarget: Equatable {
    case deck(DeckSource)
    case month(MonthBucket)
    case group(GroupKind)

    static func == (a: RedoTarget, b: RedoTarget) -> Bool {
        switch (a, b) {
        case (.deck(let x), .deck(let y)): x == y
        case (.month(let x), .month(let y)): x.key == y.key
        case (.group(let x), .group(let y)): x == y
        default: false
        }
    }
}

/// Resets "keep" decisions for a category so it can be swiped again.
@Observable
final class RedoService {
    private let library: PhotoLibraryService
    private let reviews: ReviewStore
    private let duplicates: DuplicateScanner
    private let analysis: PeopleScanner

    init(library: PhotoLibraryService, reviews: ReviewStore, duplicates: DuplicateScanner, analysis: PeopleScanner) {
        self.library = library
        self.reviews = reviews
        self.duplicates = duplicates
        self.analysis = analysis
    }

    @discardableResult
    func redo(_ target: RedoTarget) -> Int {
        let ids: Set<String>
        switch target {
        case .deck(let source): ids = Set(library.ids(for: source, analyzedIDs: analysis.ids(for: source)))
        case .month(let bucket): ids = Set(bucket.assetIDs)
        case .group(.duplicates): ids = duplicates.unresolveAll()
        case .group(.similar): ids = duplicates.unresolveAll(similar: true)
        case .group(.bursts): ids = Set(library.bursts.flatMap(\.assetIDs))
        }
        let count = reviews.resetKeeps(ids)
        Haptics.success()
        return count
    }
}

/// Press-and-hold "Redo" plus a confirmation alert.
private struct RedoMenu: ViewModifier {
    let target: RedoTarget
    let title: String
    @Environment(RedoService.self) private var redo
    @Environment(ToastCenter.self) private var toasts
    @State private var confirming = false

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button("Redo \(title)", systemImage: RedoSymbol.name) { confirming = true }
            }
            .alert("Redo \(title)?", isPresented: $confirming) {
                Button("Redo", role: .destructive) {
                    let n = redo.redo(target)
                    toasts.show(n == 0 ? "\(title) is ready to swipe again" : "\(plural(n, "photo")) back in \(title)")
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(RedoMenu.message)
            }
    }

    static let message = "Photos you kept will come back so you can swipe them again. Deleted photos stay deleted, and anything in Trash stays there."
}

extension View {
    func redoMenu(_ target: RedoTarget, title: String) -> some View {
        modifier(RedoMenu(target: target, title: title))
    }
}

/// Top-right icon on finished screens that starts the category over, with the same confirmation.
/// `label` styles the icon to match the screen's other top-bar buttons.
struct RedoButton<Label: View>: View {
    static var symbol: String { RedoSymbol.name }
    let target: RedoTarget
    let title: String
    let onDone: () -> Void
    @ViewBuilder var label: (String) -> Label
    @Environment(RedoService.self) private var redo
    @State private var confirming = false

    var body: some View {
        Button { confirming = true } label: { label(Self.symbol) }
            .accessibilityLabel("Redo \(title)")
            .accessibilityIdentifier("redo.button")
            .alert("Redo \(title)?", isPresented: $confirming) {
                Button("Redo", role: .destructive) {
                    redo.redo(target)
                    onDone()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(RedoMenu.message)
            }
    }
}

enum RedoSymbol {
    static let name = "arrow.clockwise"
}
