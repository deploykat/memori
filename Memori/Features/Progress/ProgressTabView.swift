import Charts
import SwiftUI
import MemoriKit

/// Library-wide progress: how much is cleared, month heatmap, space freed per week, and where the space is.
struct ProgressTabView: View {
    @Environment(\.theme) private var theme
    @Environment(PhotoLibraryService.self) private var library
    @Environment(ReviewStore.self) private var reviews
    @Environment(GameStore.self) private var game
    @Environment(AlbumStore.self) private var albumStore
    @Environment(DuplicateScanner.self) private var duplicates
    @Environment(PeopleScanner.self) private var analysis

    @State private var weeks: [ProgressStats.Week] = []

    /// The expensive numbers, computed off the main thread and only while this tab is on screen,
    /// so swiping elsewhere never recomputes library-wide stats.
    @State private var snapshot = Snapshot()
    @State private var isVisible = false

    struct Snapshot {
        /// False until the first background computation lands; the overview shows a spinner meanwhile.
        var loaded = false
        var fraction = 0.0
        var items = 0
        var rows: [ProgressStats.YearRow] = []
        var wins: [Win] = []
    }

    /// Inputs that should trigger a refresh; only read (and so only observed) while visible.
    private var refreshKey: [Int] {
        guard isVisible else { return [] }
        return [reviews.reviewed.count, library.version, library.months.count, library.sizes == nil ? 0 : 1,
                game.state.totalDeleted, duplicates.groups.count, duplicates.similarGroups.count, library.bursts.count,
                analysis.lowQualityIDs.count, analysis.documentIDs.count, analysis.savedIDs.count]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    overview
                    heatmap
                    weeklyChart
                    biggestWins
                    stats
                    achievements
                }
                .padding()
                .foregroundStyle(theme.text)
            }
            .background { ThemeBackground() }
            .navigationTitle("Progress")
            .navigationDestination(for: DeckSource.self) { SwipeDeckView(source: $0, title: $0.title) }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .duplicates: GroupResolveView()
                case .similar: GroupResolveView(kind: .similar)
                case .bursts: GroupResolveView(kind: .bursts)
                case .trash: TrashView()
                }
            }
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
            .task(id: refreshKey) {
                guard isVisible else { return }
                try? await Task.sleep(for: .milliseconds(150)) // coalesce bursts of changes
                guard !Task.isCancelled else { return }
                await refresh()
            }
            .task(id: library.version) { await library.measureSizesIfNeeded() }
            .task(id: game.state.totalDeleted) {
                weeks = ProgressStats.weeklyFreed(await reviews.deletionsInBackground(), weeks: 8, now: .now)
            }
        }
    }

    // MARK: Overview

    private var overview: some View {
        let fraction = snapshot.fraction
        let items = snapshot.items
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                if snapshot.loaded {
                    Text("\(Int((fraction * 100).rounded()))%")
                        .font(.system(size: 44, weight: .bold, design: .serif).monospacedDigit())
                        .accessibilityIdentifier("progress.percent")
                } else {
                    ProgressView().controlSize(.large).frame(height: 52)
                }
                Text("cleared").font(theme.headline(.title3)).foregroundStyle(theme.secondary)
                Spacer()
            }
            ProgressView(value: fraction).tint(.accentColor)
            HStack {
                Text(plural(items, "item"))
                Text("·")
                if let sizes = library.sizes {
                    Text("Library \(Bytes.format(sizes.total))")
                } else {
                    Text("Measuring library…")
                }
                Spacer()
                Text("Freed \(Bytes.format(game.state.bytesFreed))")
            }
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(theme.secondary)
        }
        .padding()
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14))
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 14))
        .shareCard {
            guard items > 0 else { return nil }
            return .progress(percent: Int((fraction * 100).rounded()), freed: game.state.bytesFreed, items: items)
        }
    }

    // MARK: Heatmap

    private static let monthLetters = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]

    private var heatmap: some View {
        let rows = snapshot.rows
        return VStack(alignment: .leading, spacing: 8) {
            Text("By month").font(theme.headline(.title3).bold())
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                GridRow {
                    Text("")
                    ForEach(0..<12, id: \.self) { m in
                        Text(Self.monthLetters[m]).font(.caption2).foregroundStyle(theme.secondary)
                    }
                }
                ForEach(rows) { row in
                    GridRow {
                        Text(String(row.year)).font(.caption.monospacedDigit()).foregroundStyle(theme.secondary)
                            .lineLimit(1).fixedSize()
                        ForEach(0..<12, id: \.self) { m in
                            cell(row.year, m, row.months[m])
                        }
                    }
                }
            }
            HStack(spacing: 6) {
                Text("Not started").font(.caption2).foregroundStyle(theme.secondary)
                ForEach([0.0, 0.33, 0.66, 1.0], id: \.self) { f in
                    RoundedRectangle(cornerRadius: 3).fill(Self.heat(f)).frame(width: 12, height: 12)
                }
                Text("Cleared").font(.caption2).foregroundStyle(theme.secondary)
            }
        }
    }

    @ViewBuilder
    private func cell(_ year: Int, _ month: Int, _ fraction: Double?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        if let fraction {
            NavigationLink(value: DeckSource.month(MonthKey(year: year, month: month + 1))) {
                shape.fill(Self.heat(fraction)).aspectRatio(1, contentMode: .fit)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(Self.monthLetters[month]) \(year), \(Int(fraction * 100)) percent cleared")
        } else {
            shape.strokeBorder(.quaternary, lineWidth: 1).aspectRatio(1, contentMode: .fit)
                .accessibilityHidden(true)
        }
    }

    /// One hue, light → dark with progress.
    private static func heat(_ f: Double) -> Color { Color.accentColor.opacity(0.12 + 0.88 * f) }

    // MARK: Weekly freed

    @State private var selectedWeek: Date?

    private var weeklyChart: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Freed per week").font(theme.headline(.title3).bold())
            if let pick = selectedWeek, let week = weeks.last(where: { $0.start <= pick }) {
                Text("\(week.start.formatted(.dateTime.day().month().locale(.appEnglish))): \(Bytes.format(week.bytes))")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(theme.secondary)
            } else {
                Text("Last 8 weeks · tap a bar").font(.subheadline).foregroundStyle(theme.secondary)
            }
            if weeks.allSatisfy({ $0.bytes == 0 }) {
                Text("Nothing deleted yet. Confirm a delete and it shows up here.")
                    .font(.subheadline).foregroundStyle(theme.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 12))
            } else {
            Chart(weeks, id: \.start) { week in
                BarMark(x: .value("Week", week.start, unit: .weekOfYear), y: .value("Freed", week.bytes))
                    .foregroundStyle(Color.accentColor.opacity(isSelected(week) ? 1 : 0.35))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
            }
            .chartXSelection(value: $selectedWeek)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(.quaternary)
                    AxisValueLabel { if let v = value.as(Int64.self) { Text(Bytes.format(v)) } }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(.appEnglish))
                }
            }
            .frame(height: 160)
            }
        }
    }

    private func isSelected(_ week: ProgressStats.Week) -> Bool {
        guard let pick = selectedWeek else { return true }
        return weeks.last(where: { $0.start <= pick })?.start == week.start
    }

    // MARK: Stats & milestones

    private var stats: some View {
        let s = game.state
        let items: [(String, String)] = [
            ("Memories revisited", "\(s.totalSwipes)"), ("Years visited", "\(s.visitedYears.count)"),
            ("Albums filled", "\(albumsFilled)"), ("Space freed", Bytes.format(s.bytesFreed)),
        ]
        return VStack(alignment: .leading, spacing: 8) {
            Text("Stats").font(theme.headline(.title3).bold())
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(items, id: \.0) { label, value in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(value).font(theme.headline(.title3).bold().monospacedDigit())
                        Text(label).font(.caption).foregroundStyle(theme.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    /// Number of distinct albums the user has filed photos into.
    private var albumsFilled: Int { albumStore.log.albumsFilled }

    private var achievements: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Milestones \(game.unlocked.count)/\(Achievements.all.count)").font(theme.headline(.title3).bold())
                .accessibilityIdentifier("progress.achievements")
            VStack(spacing: 0) {
                ForEach(Achievements.all) { a in
                    AchievementRow(achievement: a, unlockedAt: game.unlocked[a.id], progress: a.progress(game.state))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .contentShape(.contextMenuPreview, Rectangle())
                        .shareCard {
                            game.unlocked[a.id].map { .achievement(title: a.title, detail: a.detail, symbol: a.symbol, date: $0) }
                        }
                    if a.id != Achievements.all.last?.id { Divider().padding(.leading, 70) }
                }
            }
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    // MARK: Biggest wins

    struct Win: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let bytes: Int64
        let count: Int
        let route: Route
    }

    enum Route {
        case deck(DeckSource)
        case group(HomeRoute)
    }

    private var wins: [Win] { snapshot.wins }

    private func refresh() async {
        let reviewed = reviews.reviewed
        let months = library.months
        let sizes = library.sizes
        // Duplicates/Bursts: everything except one keeper per group could go.
        let dupGroups = duplicates.groups.map(\.assetIDs)
        let burstGroups = library.bursts.map { ($0.assetIDs, $0.picks) }
        let (dupExtras, burstExtras) = await Self.groupExtras(dupGroups, burstGroups, reviewed: reviewed)
        let candidates: [(title: String, symbol: String, ids: [String], route: Route)] = sizes.map { sizes in [
            ("Large Videos", "film.stack", SupporterStore.cachedHasVideos ? sizes.videoIDs : [], .deck(.videos)),
            ("Duplicates", "square.on.square", dupExtras, .group(.duplicates)),
            ("Bursts", "square.stack.3d.down.right", burstExtras, .group(.bursts)),
            ("Screenshots", "camera.viewfinder", sizes.screenshotIDs, .deck(.screenshots)),
            ("Blurry", "camera.filters", analysis.lowQualityIDs, .deck(.lowQuality)),
            ("Documents", "doc.text.viewfinder", analysis.documentIDs, .deck(.documents)),
            ("Saved from Apps", "square.and.arrow.down", analysis.savedIDs, .deck(.savedFromApps)),
        ] } ?? []
        let result = await Perf.measure("progress.refresh") {
            await Self.compute(months: months, reviewed: reviewed, sizes: sizes?.bytes ?? [:], lists: candidates.map(\.ids))
        }
        let wins = zip(candidates, result.estimates).map { c, e in
            Win(id: c.title, title: c.title, symbol: c.symbol, bytes: e.bytes, count: e.count, route: c.route)
        }
        snapshot = Snapshot(loaded: true, fraction: result.fraction, items: result.items, rows: result.rows,
                            wins: wins.filter { $0.count > 0 }.sorted { $0.bytes > $1.bytes })
    }

    @concurrent
    private nonisolated static func groupExtras(_ dups: [[String]], _ bursts: [([String], Set<String>)], reviewed: Set<String>) async -> ([String], [String]) {
        let dupExtras = dups.filter { $0.count(where: { !reviewed.contains($0) }) >= 2 }.flatMap { $0.dropFirst() }
        let burstExtras = bursts.flatMap { ids, picks in ids.filter { !picks.contains($0) } }
        return (dupExtras, burstExtras)
    }

    private struct Computed: Sendable {
        var fraction: Double
        var items: Int
        var rows: [ProgressStats.YearRow]
        var estimates: [(bytes: Int64, count: Int)]
    }

    @concurrent
    private nonisolated static func compute(months: [MonthBucket], reviewed: Set<String>, sizes: [String: Int64], lists: [[String]]) async -> Computed {
        Computed(
            fraction: ProgressStats.clearedFraction(months, reviewed: reviewed),
            items: months.reduce(0) { $0 + $1.assetIDs.count },
            rows: ProgressStats.monthGrid(months, reviewed: reviewed),
            estimates: lists.map { ids in
                (ProgressStats.estimate(ids, sizes: sizes, reviewed: reviewed), ids.count { !reviewed.contains($0) })
            }
        )
    }

    private var biggestWins: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Biggest wins left").font(theme.headline(.title3).bold())
            if library.sizes == nil {
                HStack { ProgressView(); Text("Measuring…").foregroundStyle(theme.secondary) }
            } else if wins.isEmpty {
                Text("Nothing obvious left to clean").foregroundStyle(theme.secondary)
            } else {
                ForEach(wins) { w in
                    winLink(w) {
                        HStack {
                            Image(systemName: w.symbol).frame(width: 28).foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading) {
                                Text(w.title).font(.headline)
                                Text(plural(w.count, "item")).font(.caption).foregroundStyle(theme.secondary)
                            }
                            Spacer()
                            Text("~\(Bytes.format(w.bytes))").font(.subheadline.monospacedDigit()).foregroundStyle(theme.secondary)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("win.\(w.id)")
                }
            }
        }
    }

    @ViewBuilder
    private func winLink(_ w: Win, @ViewBuilder label: () -> some View) -> some View {
        switch w.route {
        case .deck(let source): NavigationLink(value: source, label: label)
        case .group(let route): NavigationLink(value: route, label: label)
        }
    }
}
