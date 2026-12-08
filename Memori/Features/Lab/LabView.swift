import SwiftUI
import MemoriKit

/// The Expert tab: build your own deck by media, kind, people, content, source, shape, place, size and dates,
/// pick an order, then swipe.
struct LabView: View {
    @Environment(\.theme) private var theme
    @Environment(PhotoLibraryService.self) private var library
    @Environment(ReviewStore.self) private var reviews
    @Environment(PeopleScanner.self) private var analysis
    @Environment(SupporterStore.self) private var supporter
    @State private var showPack = false

    /// The last query, remembered between launches.
    @AppStorage("lab.query") private var stored = Data()
    @State private var query = LabQuery()
    @State private var limitDates = false
    @State private var matches: [String] = []
    @State private var matchBytes: Int64 = 0
    @State private var counting = false
    @State private var albums: [PhotoLibraryService.Album] = []

    private static let sizeSteps: [(String, Int64)] = [("Any", 0), ("1 MB", 1_000_000), ("10 MB", 10_000_000),
                                                       ("50 MB", 50_000_000), ("100 MB", 100_000_000),
                                                       ("500 MB", 500_000_000), ("1 GB", 1_000_000_000),
                                                       ("2 GB", 2_000_000_000), ("5 GB", 5_000_000_000),
                                                       ("10 GB", 10_000_000_000)]

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section("Show") {
                        Picker("Media", selection: mediaBinding) {
                            Text("Both").tag(LabQuery.Media.both)
                            Text("Photos").tag(LabQuery.Media.photos)
                            Text("Videos").tag(LabQuery.Media.videos)
                        }
                        .pickerStyle(.segmented)
                        Picker("People", selection: $query.people) {
                            Text("Any").tag(LabQuery.People.any)
                            Text("With people").tag(LabQuery.People.with)
                            Text("No people").tag(LabQuery.People.without)
                            Text("Groups (3+)").tag(LabQuery.People.group)
                        }
                        .accessibilityIdentifier("lab.people")
                    }

                    Section("Album") {
                        Picker("Album", selection: $query.albumID) {
                            Text("All photos").tag(String?.none)
                            ForEach(albums) { Text($0.title).tag(String?.some($0.id)) }
                        }
                        .accessibilityIdentifier("lab.album")
                    }

                    Section {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(ContentTag.allCases, id: \.self) { tag in
                                tagChip(tag)
                            }
                        }
                        .padding(.vertical, 4)
                    } header: {
                        Text("Contains")
                    } footer: {
                        if !analysis.isComplete {
                            // Content and people filters use the background scan; unscanned photos don't match yet.
                            Text("Scanning \(Int(analysis.progress.fraction * 100))%")
                        }
                    }

                    Section("Kind") {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(MediaKind.allCases.filter { query.media == .both || $0.isVideoKind == (query.media == .videos) }, id: \.self) { kind in
                                chip(kind.title, kind.symbol, on: query.kinds.contains(kind), id: "lab.kind.\(kind.rawValue)") {
                                    if query.kinds.contains(kind) { query.kinds.remove(kind) } else { query.kinds.insert(kind) }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    Section("Source") {
                        Picker("From", selection: $query.source) {
                            Text("Anywhere").tag(LabQuery.Source.any)
                            Text("Camera").tag(LabQuery.Source.camera)
                            Text("Saved from apps").tag(LabQuery.Source.saved)
                            Text("Screenshots").tag(LabQuery.Source.screenshots)
                        }
                        Toggle("Favorites only", isOn: $query.favoritesOnly)
                    }

                    Section("Shape & size") {
                        Picker("Orientation", selection: $query.orientation) {
                            Text("Any").tag(LabQuery.Orientation.any)
                            Text("Portrait").tag(LabQuery.Orientation.portrait)
                            Text("Landscape").tag(LabQuery.Orientation.landscape)
                            Text("Square").tag(LabQuery.Orientation.square)
                        }
                        Picker("File size at least", selection: $query.minBytes) {
                            ForEach(Self.sizeSteps, id: \.1) { Text($0.0).tag($0.1) }
                        }
                        Toggle("Low resolution (under 2 MP)", isOn: $query.lowResolution)
                        if query.media != .photos {
                            Picker("Video length", selection: $query.length) {
                                Text("Any").tag(LabQuery.Length.any)
                                Text("Under 10 s").tag(LabQuery.Length.short)
                                Text("10 s – 1 min").tag(LabQuery.Length.medium)
                                Text("Over 1 min").tag(LabQuery.Length.long)
                            }
                        }
                    }

                    Section("Place") {
                        Picker("Location", selection: $query.location) {
                            Text("Any").tag(LabQuery.Location.any)
                            Text("Has location").tag(LabQuery.Location.with)
                            Text("No location").tag(LabQuery.Location.without)
                        }
                    }

                    Section("Dates") {
                        Toggle("Limit dates", isOn: $limitDates)
                        if limitDates {
                            DatePicker("From", selection: Binding(get: { query.from ?? .now.addingTimeInterval(-365 * 86_400) },
                                                                  set: { query.from = $0 }), displayedComponents: .date)
                            DatePicker("To", selection: Binding(get: { query.to ?? .now }, set: { query.to = $0 }),
                                       displayedComponents: .date)
                        }
                    }

                    Section("Order") {
                        Picker("Sort", selection: $query.sort) {
                            Text("Newest first").tag(LabQuery.Sort.newest)
                            Text("Oldest first").tag(LabQuery.Sort.oldest)
                            Text("Largest first").tag(LabQuery.Sort.largest)
                            Text("Smallest first").tag(LabQuery.Sort.smallest)
                            Text("Random").tag(LabQuery.Sort.random)
                        }
                        Toggle("Include already swiped", isOn: $query.includeReviewed)
                    }

                    Section {
                        Button("Reset filters", role: .destructive) {
                            query = LabQuery()
                            limitDates = false
                        }
                    }
                }
                .listRowBackground(theme.surface)
            }
            // Always-visible result count + start button, so you see matches change as you filter.
            .safeAreaInset(edge: .bottom) {
                NavigationLink(value: DeckSource.lab(query)) {
                    HStack {
                        if counting { ProgressView().tint(.white) }
                        Text(matches.isEmpty ? "No matches" : "Swipe \(plural(matches.count, "item"))").bold()
                        if matchBytes > 0 { Text("· \(Bytes.format(matchBytes))").opacity(0.8) }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(.white)
                    .background(matches.isEmpty ? theme.secondary : theme.accent, in: Capsule())
                }
                .disabled(matches.isEmpty)
                .accessibilityIdentifier("lab.start")
                .padding(.horizontal)
                .padding(.bottom, 8)
                .background(theme.barBackground)
            }
            .scrollContentBackground(.hidden)
            .background { ThemeBackground() }
            .navigationTitle("Magic")
            .navigationDestination(for: DeckSource.self) { SwipeDeckView(source: $0, title: deckTitle($0)) }
            .onAppear(perform: load)
            .sheet(isPresented: $showPack) { SupporterPackSheet() }
            .onChange(of: supporter.hasVideos) { _, owned in if !owned { forcePhotos() } }
            .onChange(of: query) { _, q in stored = (try? JSONEncoder().encode(q)) ?? stored }
            .onChange(of: query.media) { _, media in
                // Drop kinds and length that no longer apply.
                if media != .both { query.kinds = query.kinds.filter { $0.isVideoKind == (media == .videos) } }
                if media == .photos { query.length = .any }
            }
            .onChange(of: limitDates) { _, on in
                if !on { query.from = nil; query.to = nil }
            }
            .task(id: CountKey(query: query, scanned: analysis.traits.count, reviewed: reviews.reviewed.count)) {
                try? await Task.sleep(for: .milliseconds(250)) // let the user finish adjusting
                guard !Task.isCancelled else { return }
                await count()
            }
        }
    }

    private struct CountKey: Equatable {
        let query: LabQuery
        let scanned: Int
        let reviewed: Int
    }

    /// An album-filtered deck is named after the album.
    private func deckTitle(_ source: DeckSource) -> String {
        if case .lab(let q) = source, let id = q.albumID, let album = albums.first(where: { $0.id == id }) { return album.title }
        return source.title
    }

    private func load() {
        albums = library.userAlbums()
        if let saved = try? JSONDecoder().decode(LabQuery.self, from: stored) {
            query = saved
            limitDates = saved.from != nil || saved.to != nil
        }
        // A deleted album falls back to all photos.
        if let id = query.albumID, !albums.contains(where: { $0.id == id }) { query.albumID = nil }
        forcePhotos()
    }

    /// Free tier: Magic is photos only, and Videos / Both open the pack instead of selecting.
    private var mediaBinding: Binding<LabQuery.Media> {
        Binding(
            get: { supporter.hasVideos ? query.media : .photos },
            set: { new in
                if supporter.hasVideos || new == .photos { query.media = new } else { showPack = true }
            })
    }

    private func forcePhotos() {
        if !supporter.hasVideos, query.media != .photos { query.media = .photos }
    }

    private func count() async {
        counting = true
        defer { counting = false }
        if query.minBytes > 0 || query.sort == .largest || query.sort == .smallest {
            await library.measureSizesIfNeeded()
        }
        let ids = await library.labIDs(query: query, traits: analysis.traits, reviewed: reviews.reviewed)
        matches = ids
        let sizes = library.sizes?.bytes ?? [:]
        matchBytes = ids.reduce(0) { $0 + (sizes[$1] ?? 0) }
    }

    private func tagChip(_ tag: ContentTag) -> some View {
        chip(tag.title, tag.symbol, on: query.tags.contains(tag), id: "lab.tag.\(tag.rawValue)") {
            if query.tags.contains(tag) { query.tags.remove(tag) } else { query.tags.insert(tag) }
        }
    }

    private func chip(_ title: String, _ symbol: String, on: Bool, id: String, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(on ? theme.accent.opacity(0.18) : theme.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? theme.accent : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
