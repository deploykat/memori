import BackgroundTasks
import MemoriKit
import SwiftData
import SwiftUI

extension Locale {
    /// The UI is English-only, so dates and numbers follow suit regardless of the device region.
    static let appEnglish = Locale(identifier: "en_US")
}

@main
struct MemoriApp: App {
    private let container: ModelContainer
    @State private var library: PhotoLibraryService
    @State private var reviews: ReviewStore
    @State private var game: GameStore
    @State private var scanner: DuplicateScanner
    @State private var people: PeopleScanner
    @State private var actions: AssetActions
    @State private var toasts: ToastCenter
    @State private var bookmarks: BookmarkStore
    @State private var backup: BackupService
    @State private var scanGate = ScanGate()
    @State private var redo: RedoService
    @State private var albums = AlbumStore()
    @State private var supporter = SupporterStore()
    @State private var onboarding = OnboardingState()
    @AppStorage(SettingKey.appearance) private var appearance: AppAppearance = .system
    @AppStorage(SettingKey.amoled) private var amoled = false
    @AppStorage(SettingKey.theme) private var themeID = Theme.defaultID

    init() {
        // AMOLED used to be a fourth Appearance choice; it is now its own switch on top of Dark.
        if UserDefaults.standard.string(forKey: SettingKey.appearance) == "amoled" {
            UserDefaults.standard.set(AppAppearance.dark.rawValue, forKey: SettingKey.appearance)
            UserDefaults.standard.set(true, forKey: SettingKey.amoled)
        }
        Perf.launchStart = Date()
        Theme.styleNavigationBars(Theme.named(UserDefaults.standard.string(forKey: SettingKey.theme) ?? Theme.defaultID))
        // Shake undoes the last swipe in the deck; no system "Undo Typing" alert.
        UIApplication.shared.applicationSupportsShakeToEdit = false
        let container = try! ModelContainer(
            for: ReviewRecord.self, PlayerStats.self, UnlockedAchievement.self,
            Bookmark.self, // no longer used; kept so existing stores open without a migration
            DuplicateGroupRecord.self, DuplicateScanCursor.self, PeopleScanResult.self,
            // Local only. With the iCloud entitlement (galaxy) SwiftData would otherwise try to mirror this store to
            // CloudKit, reject the schema (unique / non-optional attributes) and crash at launch.
            configurations: ModelConfiguration(cloudKitDatabase: .none)
        )
        self.container = container
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "debugResetData") {
            let ctx = container.mainContext
            for type in [ReviewRecord.self, PlayerStats.self, UnlockedAchievement.self, Bookmark.self,
                         DuplicateGroupRecord.self, DuplicateScanCursor.self, PeopleScanResult.self] as [any PersistentModel.Type] {
                try? ctx.delete(model: type)
            }
            try? ctx.save()
            for k in ["galaxy.myName", "galaxy.myRecord", "galaxy.hiddenRecords"] { UserDefaults.standard.removeObject(forKey: k) }
        }
        #endif
        let library = PhotoLibraryService()
        let reviews = ReviewStore(context: container.mainContext)
        _library = State(initialValue: library)
        _reviews = State(initialValue: reviews)
        let game = GameStore(context: container.mainContext)
        let toasts = ToastCenter()
        EditJobs.shared.reviews = reviews
        EditJobs.shared.toasts = toasts
        _game = State(initialValue: game)
        _toasts = State(initialValue: toasts)
        _actions = State(initialValue: AssetActions(game: game, toasts: toasts))
        _bookmarks = State(initialValue: BookmarkStore(context: container.mainContext))
        let scanner = DuplicateScanner(context: container.mainContext)
        let people = PeopleScanner(context: container.mainContext, duplicates: scanner)
        _scanner = State(initialValue: scanner)
        _people = State(initialValue: people)
        _redo = State(initialValue: RedoService(library: library, reviews: reviews, duplicates: scanner, analysis: people))
        BackgroundScan.register(people: people)
        let backup = BackupService(context: container.mainContext)
        #if DEBUG
        if let path = UserDefaults.standard.string(forKey: "debugBackupFolder") {
            try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            backup.setFolder(URL(fileURLWithPath: path, isDirectory: true), createSubfolder: false)
            backup.autoEnabled = true
        }
        #endif
        _backup = State(initialValue: backup)
    }

    /// The chosen theme; AMOLED swaps in pure black where the theme allows it.
    private var theme: Theme {
        let base = Theme.named(themeID)
        return amoled ? base.black() : base
    }

    private func applyInterfaceStyle() {
        let style = theme.forcesDark ? .dark : appearance.interfaceStyle
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(reviews)
                .environment(game)
                .environment(scanner)
                .environment(people)
                .environment(actions)
                .environment(toasts)
                .environment(bookmarks)
                .environment(backup)
                .environment(EditJobs.shared)
                .environment(scanGate)
                .environment(redo)
                .environment(albums)
                .environment(supporter)
                .environment(onboarding)
                .environment(\.locale, .appEnglish)
                .environment(\.theme, theme)
                .tint(theme.accent)
                // Set on the windows (not preferredColorScheme) so going back to System takes effect at once
                // and UIKit sheets (share sheet, pickers) follow too.
                .task { await supporter.load() }
                .onChange(of: supporter.hasVideos) { library.mediaFilterChanged() }
                .onAppear { applyInterfaceStyle() }
                .onChange(of: appearance) { applyInterfaceStyle() }
                .onChange(of: themeID) {
                    Theme.styleNavigationBars(theme)
                    applyInterfaceStyle()
                }
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @Environment(PhotoLibraryService.self) private var library
    @Environment(GameStore.self) private var game
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ReviewStore.self) private var reviews
    @Environment(DuplicateScanner.self) private var scanner
    @Environment(PeopleScanner.self) private var people
    @Environment(BackupService.self) private var backup
    @Environment(ScanGate.self) private var scanGate
    @Environment(BookmarkStore.self) private var bookmarks
    @Environment(OnboardingState.self) private var onboarding
    @Environment(\.theme) private var theme
    /// Set by a `memori://galaxy` link (the game's Memori star opens it).
    @State private var linkedGalaxy = false

    var body: some View {
        Group {
            // Everyone sees the intro once; with access already granted the permission screen is skipped.
            if onboarding.stage == .intro {
                OnboardingView()
            } else if !library.hasAccess {
                PermissionView()
            } else if onboarding.stage == .firstMemory {
                FirstMemoryView()
            } else {
                // Each tab is rebuilt when the theme changes, so its UIKit navigation bar picks up the
                // re-applied bar appearance. The TabView itself stays, keeping the selected tab.
                TabView {
                    Tab("Memories", systemImage: "photo.stack") { HomeView().id(theme.id) }
                    Tab("Magic", systemImage: "wand.and.stars") { LabView().id(theme.id) }
                    Tab("Progress", systemImage: "chart.bar.fill") { ProgressTabView().id(theme.id) }
                    Tab("Settings", systemImage: "gearshape") { SettingsView().id(theme.id) }
                }
                .fullScreenCover(isPresented: $linkedGalaxy) { GalaxyView() }
            }
        }
        // memori:// only brings the app forward; memori://galaxy opens the galaxy once the tabs are showing.
        .onOpenURL { url in
            if CrossPromo.route(for: url) == .galaxy, onboarding.stage != .intro, onboarding.stage != .firstMemory,
               library.hasAccess {
                linkedGalaxy = true
            }
        }
        .overlay { RewardOverlays() }
        .overlay { EditJobsBar() }
        .overlay { ToastOverlay() }
        .overlay { PetalsView(trigger: game.petalsTrigger) }
        // Re-runs on library changes, and resumes scans when Low Power Mode / heat clears.
        .task { await people.restore() }
        .task(id: "\(library.version)-\(scanGate.allowed)") {
            await library.reindex()
            #if DEBUG
            // simctl can't make albums, so UI tests ask for one by name.
            if library.hasAccess, let name = UserDefaults.standard.string(forKey: "debugSeedAlbum") {
                await PhotoLibraryService.seedAlbumIfMissing(named: name)
            }
            if library.hasAccess, UserDefaults.standard.bool(forKey: "debugRestoreOnLaunch"), let url = backup.backupFileURL,
               let snapshot = try? backup.read(url) {
                _ = await backup.restore(snapshot, reviews: reviews, game: game, bookmarks: bookmarks)
            }
            #endif
            // One analysis pass (people, quality, duplicates) runs at low priority while the app stays usable.
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "debugNoScan") { return } // keeps UI tests snappy
            #endif
            if library.hasAccess {
                await people.scan()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                library.refreshStatus()
            } else {
                reviews.save()
                if phase == .background {
                    Task { await backup.backupIfDue() }
                    if !people.isComplete { BackgroundScan.schedule() }
                }
            }
        }
    }
}

private struct PermissionView: View {
    @Environment(PhotoLibraryService.self) private var library
    @Environment(\.openURL) private var openURL
    @Environment(\.theme) private var theme

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("Photo Access Needed").font(theme.headline(.title2)).foregroundStyle(theme.text)
            } icon: {
                Image(systemName: "photo.on.rectangle.angled").foregroundStyle(theme.accent)
            }
        } description: {
            Text("Memori needs your photo library so you can walk through your memories and let go of the ones you don't need. Nothing leaves your device.")
        } actions: {
            if library.status == .notDetermined {
                Button("Allow Access") { Task { await library.requestAccess() } }
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .background { ThemeBackground() }
    }
}

extension Theme {
    /// Navigation titles are UIKit-drawn, so the headline design and ink colour are set through appearance.
    /// Only bars created afterwards pick it up; the root rebuilds its tabs on a theme change, and Settings
    /// calls this before saving a new theme so the rebuilt bars already see it.
    static func styleNavigationBars(_ theme: Theme) {
        let ink = UIColor(theme.text)
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: UIFont.headline(.largeTitle, design: theme.headlineDesign),
                                        .foregroundColor: ink]
        bar.titleTextAttributes = [.font: UIFont.headline(.headline, design: theme.headlineDesign, weight: .semibold),
                                   .foregroundColor: ink]
    }
}
