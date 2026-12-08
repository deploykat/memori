import SwiftUI
import MemoriKit

struct HomeView: View {
    @AppStorage(SettingKey.mediaFilter) private var storedFilter: MediaFilter = .both
    @Environment(SupporterStore.self) private var supporter
    @State private var showPack = false
    @Environment(PhotoLibraryService.self) private var library
    @Environment(ReviewStore.self) private var reviews
    @Environment(GameStore.self) private var game
    @Environment(OnboardingState.self) private var onboarding
    @Environment(\.theme) private var theme

    private var mediaFilter: MediaFilter { .effective(stored: storedFilter, isSupporter: supporter.hasVideos) }
    private var videoBytes: Int64 { library.videoSizes.values.reduce(0, +) }
    /// Categories grid open (all tiles) or closed (the first four). Closed by default; remembered.
    @AppStorage(SettingKey.homeCategoriesOpen) private var categoriesOpen = false

    private enum HomeTile: Hashable {
        case recents, onThisDay, duplicates, similar, random, noPeople, lowQuality, documents, savedFromApps, bursts, screenshots,
             videos, lockedVideos, trash
    }

    /// Grid order. Photo-only tiles drop out when Show = Videos.
    private var tiles: [HomeTile] {
        let photos = mediaFilter != .videos
        var t: [HomeTile] = [.recents, .onThisDay]
        if photos { t.append(.duplicates) }
        t.append(.random)
        if photos { t += [.similar, .noPeople, .lowQuality, .documents, .savedFromApps, .bursts, .screenshots] }
        if !supporter.hasVideos { t.append(.lockedVideos) } else if mediaFilter != .photos { t.append(.videos) }
        t.append(.trash)
        return t
    }

    @ViewBuilder
    private func tile(_ tile: HomeTile) -> some View {
        switch tile {
        // Only Recents shows a count: new photos to look at. Big categories would all read "99+".
        case .recents: ModeTile(source: .recents, title: "Recents", symbol: "clock.fill", tint: theme.amber, badge: recentsLeft)
        case .onThisDay: ModeTile(source: .onThisDay, title: "On This Day", symbol: "clock.arrow.circlepath", tint: theme.accent)
        case .duplicates: DuplicatesTile(kind: .duplicates)
        case .similar: DuplicatesTile(kind: .similar)
        case .random: ModeTile(source: .random, title: "Random", symbol: "shuffle", tint: theme.keepTint)
        case .noPeople: AnalysisTile(source: .noPeople, symbol: "person.slash", tint: theme.keepTint, id: "mode.noPeople")
        case .lowQuality: AnalysisTile(source: .lowQuality, symbol: "camera.filters", tint: theme.secondary, id: "mode.lowQuality")
        case .documents: AnalysisTile(source: .documents, symbol: "doc.text.viewfinder", tint: theme.amber, id: "mode.documents")
        case .savedFromApps:
            AnalysisTile(source: .savedFromApps, symbol: "square.and.arrow.down", tint: theme.accent, id: "mode.savedFromApps")
        case .bursts: BurstsTile()
        case .screenshots: ModeTile(source: .screenshots, title: "Screenshots", symbol: "camera.viewfinder", tint: theme.secondary)
        case .videos: ModeTile(source: .videos, title: "Large Videos", symbol: "film.stack", tint: theme.amber)
        case .lockedVideos:
            Button { showPack = true } label: {
                TileLabel(title: "Large Videos", symbol: "film.stack", tint: theme.amber,
                          lock: videoBytes > 0 ? Bytes.format(videoBytes) : "")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("mode.videos.locked")
        case .trash: TrashTile()
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PlayerHeader()

                    if library.status == .limited {
                        limitedBanner
                    }

                    Button {
                        withAnimation(.snappy) { categoriesOpen.toggle() }
                    } label: {
                        HStack {
                            Text("Categories").font(theme.headline(.title3).bold()).foregroundStyle(theme.text)
                            Spacer()
                            Image(systemName: "chevron.down")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.secondary)
                                .rotationEffect(.degrees(categoriesOpen ? 0 : -90))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home.categories.toggle")
                    .accessibilityValue(categoriesOpen ? "open" : "closed")
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        // Collapsed shows the first row pair only.
                        ForEach(categoriesOpen ? tiles : Array(tiles.prefix(4)), id: \.self) { tile($0) }
                    }
                    .coachAnchor(.homeCategories)

                    HStack {
                        Text("By Month").font(theme.headline(.title3).bold()).foregroundStyle(theme.text)
                        if library.isIndexing && library.months.isEmpty { ProgressView().padding(.leading, 4) }
                    }
                    LazyVStack(spacing: 8) {
                        ForEach(library.months) { MonthRow(bucket: $0) }
                    }
                }
                .padding()
                .coachMarks(onboarding.pendingHomeTip) { onboarding.markSeen($0) }
            }
            .background { ThemeBackground() }
            .navigationTitle("Memori")
            .toolbar {
                if theme.showsCat {
                    // The cat sits above the large title, without the iOS 26 glass button behind it.
                    if #available(iOS 26, *) {
                        ToolbarItem(placement: .topBarLeading) { homeCat }.sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(placement: .topBarLeading) { homeCat }
                    }
                }
            }
            .onAppear { Perf.mark("launch.home", sinceLaunch: true) }
            .sheet(isPresented: $showPack) { SupporterPackSheet() }
            .navigationDestination(for: DeckSource.self) { source in
                SwipeDeckView(source: source, title: source.title)
            }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .duplicates: GroupResolveView()
                case .similar: GroupResolveView(kind: .similar)
                case .bursts: GroupResolveView(kind: .bursts)
                case .trash: TrashView()
                }
            }
        }
    }

    /// The little line-art cat beside the title (Autumn Sakura).
    private var homeCat: some View {
        CatFace().frame(width: 42, height: 32)
    }

    private var recentsLeft: Int {
        library.recentIDs.count { !reviews.reviewed.contains($0) }
    }

    private var limitedBanner: some View {
        HStack {
            Text("Only some photos are shared with the app").font(.subheadline)
            Spacer()
            Button("Select More") { library.presentLimitedPicker() }
                .font(.subheadline.bold())
        }
        .foregroundStyle(theme.text)
        .padding(12)
        .background(theme.amber.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
    }
}

extension DeckSource {
    var title: String {
        switch self {
        case .month(let k): MonthRow.title(for: k)
        case .random: "Random"
        case .screenshots: "Screenshots"
        case .videos: "Large Videos"
        case .onThisDay: "On This Day"
        case .recents: "Recents"
        case .noPeople: "No People"
        case .lowQuality: "Blurry"
        case .documents: "Documents"
        case .savedFromApps: "Saved from Apps"
        case .lab(let q): q.summary
        }
    }
}

private struct PlayerHeader: View {
    @Environment(GameStore.self) private var game
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            stat("\(game.state.totalSwipes)", "memories", "photo.on.rectangle.angled", theme.accent, id: "stat.swiped")
            divider
            stat("\(game.state.totalShared)", "shared", "square.and.arrow.up", theme.amber, id: "stat.shared")
            divider
            stat(Bytes.format(game.state.bytesFreed), "space freed", "leaf.fill", theme.keepTint, id: "stat.freed")
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 8)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(theme.secondary.opacity(0.2)))
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 14))
        .shareCard {
            guard game.state.totalSwipes > 0 else { return nil }
            return .stats(freed: game.state.bytesFreed, swiped: game.state.totalSwipes)
        }
    }

    private var divider: some View {
        Rectangle().fill(theme.secondary.opacity(0.2)).frame(width: 1, height: 40)
    }

    /// One centred column: icon, number, label. Three equal columns fill the card.
    private func stat(_ value: String, _ label: String, _ symbol: String, _ tint: Color, id: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.subheadline).foregroundStyle(tint)
            Text(value).font(theme.headline(.title3).bold().monospacedDigit()).foregroundStyle(theme.text)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityIdentifier(id)
            Text(label).font(.caption).foregroundStyle(theme.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

enum HomeRoute: Hashable {
    case duplicates, similar, bursts, trash
}

private struct ModeTile: View {
    let source: DeckSource
    let title: String
    let symbol: String
    let tint: Color
    var badge: Int = 0

    var body: some View {
        let tile = NavigationLink(value: source) {
            TileLabel(title: title, symbol: symbol, tint: tint, badge: badge)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mode.\(source.mode.rawValue)")
        // Random has no "finished" state to redo.
        if source == .random { tile } else { tile.redoMenu(.deck(source), title: title) }
    }
}

private struct TrashTile: View {
    @Environment(\.theme) private var theme
    var body: some View {
        NavigationLink(value: HomeRoute.trash) {
            TileLabel(title: "Trash", symbol: "trash", tint: theme.deleteTint)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mode.trash")
    }
}

/// Duplicates or Similar: both come from the background analysis pass.
private struct DuplicatesTile: View {
    let kind: GroupKind
    @Environment(\.theme) private var theme
    @Environment(DuplicateScanner.self) private var scanner
    @Environment(ReviewStore.self) private var reviews

    var body: some View {
        let similar = kind == .similar
        NavigationLink(value: similar ? HomeRoute.similar : HomeRoute.duplicates) {
            TileLabel(
                title: kind.title, symbol: similar ? "square.on.square.dashed" : "square.on.square",
                tint: similar ? theme.accent : theme.deleteTint,
                scanProgress: scanner.isScanning ? scanner.progress : nil
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(similar ? "mode.similar" : "mode.duplicates")
        .redoMenu(.group(kind), title: kind.title)
        .accessibilityValue(scanner.isScanning ? "scanning" : "ready")
    }
}

private struct BurstsTile: View {
    @Environment(\.theme) private var theme
    @Environment(PhotoLibraryService.self) private var library
    @Environment(ReviewStore.self) private var reviews

    var body: some View {
        NavigationLink(value: HomeRoute.bursts) {
            TileLabel(title: "Bursts", symbol: "square.stack.3d.down.right", tint: theme.amber)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mode.bursts")
        .redoMenu(.group(.bursts), title: "Bursts")
    }
}

/// Tile for a category filled by the background photo analysis; shows a scan ring until the pass is done.
private struct AnalysisTile: View {
    let source: DeckSource
    let symbol: String
    let tint: Color
    let id: String
    @Environment(PeopleScanner.self) private var analysis
    @Environment(ReviewStore.self) private var reviews

    var body: some View {
        NavigationLink(value: source) {
            TileLabel(
                title: source.title, symbol: symbol, tint: tint,
                scanProgress: analysis.isComplete ? nil : analysis.progress.fraction
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .redoMenu(.deck(source), title: source.title)
        .accessibilityValue(analysis.isComplete ? "ready" : "scanning")
    }
}

private struct TileLabel: View {
    let title: String
    let symbol: String
    let tint: Color
    var badge: Int = 0
    /// While a background scan runs, a small ring replaces the badge (tiles stay the same size).
    var scanProgress: Double?
    /// Free tier: the tile is locked; a small lock and the space it would free (e.g. "12.4 GB") sit top-right,
    /// so the tile keeps the same size as the others.
    var lock: String?
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Fixed icon box: SF Symbols differ in height, and every tile should be the same size.
            Image(systemName: symbol).font(.title2).foregroundStyle(tint)
                .frame(height: 30, alignment: .leading)
            Text(title).font(theme.headline(.headline)).foregroundStyle(theme.text)
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(tint.opacity(0.25)))
        .overlay(alignment: .topTrailing) {
            if let lock {
                HStack(spacing: 4) {
                    if !lock.isEmpty { Text(lock).monospacedDigit() }
                    Image(systemName: "lock.fill").imageScale(.small)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(theme.secondary)
                .padding(12)
            } else if let scanProgress {
                ZStack {
                    Circle().stroke(tint.opacity(0.25), lineWidth: 3)
                    Circle().trim(from: 0, to: max(0.03, scanProgress))
                        .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 18, height: 18)
                .padding(12)
                .animation(.linear, value: scanProgress)
            } else if badge > 0 {
                Text(badge > 99 ? "99+" : "\(badge)")
                    .font(.caption.bold()).foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(theme.accent, in: Capsule())
                    .padding(10)
                    .contentTransition(.numericText(value: Double(badge)))
            }
        }
    }
}

struct MonthRow: View {
    let bucket: MonthBucket
    @Environment(ReviewStore.self) private var reviews
    @Environment(\.theme) private var theme

    static func title(for key: MonthKey) -> String {
        let date = Calendar.current.date(from: DateComponents(year: key.year, month: key.month))!
        return date.formatted(.dateTime.month(.wide).year().locale(.appEnglish))
    }

    var body: some View {
        let done = bucket.reviewedCount(in: reviews.reviewed)
        let total = bucket.assetIDs.count
        let progress = Double(done) / Double(max(total, 1))
        NavigationLink(value: DeckSource.month(bucket.key)) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(theme.secondary.opacity(0.2), lineWidth: 5)
                    Circle().trim(from: 0, to: progress)
                        .stroke(done == total ? theme.keepTint : theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if done == total {
                        Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(theme.keepTint)
                    }
                }
                .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.title(for: bucket.key)).font(theme.headline(.body).weight(.semibold)).foregroundStyle(theme.text)
                    Text("\(done)/\(total)").font(.caption.monospacedDigit()).foregroundStyle(theme.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(theme.secondary.opacity(0.6))
            }
            .padding(12)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .redoMenu(.month(bucket), title: Self.title(for: bucket.key))
    }
}
