import SwiftUI
import MemoriKit

/// App settings. Stats and achievements live in the Progress tab.
struct SettingsView: View {
    @Environment(\.theme) private var theme
    @AppStorage(SettingKey.showFileSizes) private var showSizes = true
    @AppStorage(SettingKey.trashAbovePhoto) private var trashAbovePhoto = false
    @AppStorage(SettingKey.respectSilentMode) private var respectSilent = false
    @AppStorage(SettingKey.appearance) private var appearance: AppAppearance = .system
    @AppStorage(SettingKey.amoled) private var amoled = false
    @AppStorage(SettingKey.theme) private var themeID = Theme.defaultID
    @AppStorage(SettingKey.mediaFilter) private var mediaFilter: MediaFilter = .both
    @AppStorage(SettingKey.haptics) private var haptics = true
    @AppStorage(SettingKey.effects) private var effects = true
    @AppStorage(SettingKey.shareCaption) private var shareCaption = true
    @AppStorage(SettingKey.shareCaptionDetail) private var captionDetail: ShareCaption.Detail = .howLongAgo
    @Environment(PhotoLibraryService.self) private var library
    @Environment(OnboardingState.self) private var onboarding
    @Environment(SupporterStore.self) private var supporter
    @State private var showPack = false
    @State private var buying = false
    @State private var currentIcon: String? = UIApplication.shared.alternateIconName

    var body: some View {
        NavigationStack {
            List {
                Group {
                    themeSection
                    // Deep Space is pure black already: no Appearance choice.
                    if theme.hasAppearanceChoice {
                    Section {
                        // An always-dark theme has no light/dark choice, only AMOLED.
                        if !theme.forcesDark {
                            Picker("Appearance", selection: $appearance) {
                                ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier("settings.appearance")
                        }
                        // Pure black in dark mode (Auto at night, or Dark).
                        Toggle("AMOLED", isOn: $amoled)
                            .accessibilityIdentifier("settings.amoled")
                    } header: {
                        // Auto follows the iPhone.
                        Text("Appearance")
                    }
                    }
                    Section {
                        Picker("Show", selection: mediaFilterBinding) {
                            ForEach(MediaFilter.allCases) { f in
                                // Segmented controls can't draw a lock; a locked choice opens the pack sheet instead.
                                Text(f.title).tag(f)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("settings.mediaFilter")
                        .onChange(of: mediaFilter) { library.mediaFilterChanged() }
                        .sheet(isPresented: $showPack) { SupporterPackSheet() }
                    } header: {
                        // Applies to months, Random, Recents and On This Day.
                        Text("Swipe Through")
                    }
                    Section {
                        Toggle("Vibration", isOn: $haptics)
                        Toggle("Effects", isOn: $effects)
                        Toggle("Show file sizes", isOn: $showSizes)
                        if showSizes {
                            Toggle("Trash size above photo", isOn: $trashAbovePhoto)
                                .accessibilityIdentifier("settings.trashAbovePhoto")
                        }
                        Toggle("Respect Silent Mode", isOn: $respectSilent)
                            .onChange(of: respectSilent) { AppAudio.configure() }
                            .accessibilityIdentifier("settings.respectSilent")
                    } header: {
                        // Respect Silent Mode off: videos play with sound even on silent.
                        Text("General")
                    }
                    shareCaptionSection
                    BackupSection()
                    Section {
                        // Shows the welcome pages and the coach-mark tips again.
                        Button("Replay intro") { onboarding.replay() }
                            .accessibilityIdentifier("settings.replayIntro")
                    }
                    supportSection
                    aboutSection
                }
                .listRowBackground(theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background { ThemeBackground() }
            .navigationTitle("Settings")
        }
    }

    /// Free users can't pick Videos / Both: the tap opens the pack and the picker stays on Photos.
    private var mediaFilterBinding: Binding<MediaFilter> {
        Binding(
            get: { .effective(stored: mediaFilter, isSupporter: supporter.hasVideos) },
            set: { new in
                if supporter.hasVideos || new == .photos { mediaFilter = new } else { showPack = true }
            })
    }

    static let sourceURL = URL(string: "https://github.com/deploykat/memori")!

    /// Open source, private, everything on the phone: the README's Privacy section has the details.
    private var aboutSection: some View {
        Section {
            LabeledContent {
                Text("GPL-3.0").foregroundStyle(theme.secondary)
            } label: {
                Label("Open Source", systemImage: "chevron.left.forwardslash.chevron.right")
            }
            .accessibilityIdentifier("settings.openSource")
            Label("100% Private", systemImage: "lock.fill")
                .accessibilityIdentifier("settings.private")
            Label("Photos never leave your iPhone", systemImage: "iphone")
                .accessibilityIdentifier("settings.onDevice")
            Link(destination: Self.sourceURL) {
                HStack {
                    Label("Source Code", systemImage: "link")
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.footnote).foregroundStyle(theme.secondary)
                }
            }
            .accessibilityIdentifier("settings.sourceCode")
        } header: {
            Text("About")
        }
    }

    private var supportSection: some View {
        Section {
            if supporter.isSupporter {
                Label("Thank you for supporting Memori ♡", systemImage: "heart.fill")
                    .accessibilityIdentifier("settings.thanks")
            } else {
                Button {
                    buying = true
                    Task { _ = await supporter.purchase(); buying = false }
                } label: {
                    HStack {
                        Text("Supporter Pack")
                        Spacer()
                        Text(supporter.product?.displayPrice ?? "—").foregroundStyle(theme.secondary)
                    }
                }
                .disabled(buying)
                .accessibilityIdentifier("settings.buyPack")
            }
            iconGrid
            Button("Restore Purchases") { Task { await supporter.restore() } }
                .accessibilityIdentifier("settings.restore")
        } header: {
            Text("Support Memori")
        }
    }

    private static let icons: [(name: String?, id: String, title: LocalizedStringKey)] = [
        (nil, "default", "Default"), ("AppIcon-Black", "black", "Black"), ("AppIcon-Orange", "orange", "Orange"),
        ("AppIcon-Calico", "calico", "Calico"), ("AppIcon-Winter", "winter", "Winter Night"), ("AppIcon-Paw", "paw", "Paw"),
    ]

    private var iconGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("App Icon")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
                ForEach(Self.icons, id: \.id) { icon in
                    Button { chooseIcon(icon.name) } label: {
                        VStack(spacing: 6) {
                            Image("icon-preview-\(icon.id)")
                                .resizable().scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(theme.accent, lineWidth: currentIcon == icon.name ? 3 : 0)
                                }
                            Text(icon.title).font(.caption).foregroundStyle(theme.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.icon.\(icon.id)")
                    .accessibilityValue(currentIcon == icon.name ? "selected" : "")
                }
            }
        }
        .padding(.vertical, 4)
    }

    /// Supporters apply the icon; free users get the pack for anything but the default.
    private func chooseIcon(_ name: String?) {
        guard name == nil || supporter.isSupporter else { showPack = true; return }
        guard name != currentIcon else { return }
        UIApplication.shared.setAlternateIconName(name) { error in
            if error == nil { Task { @MainActor in currentIcon = name } }
        }
    }

    private var themeSection: some View {
        Section {
            HStack(spacing: 10) {
                ForEach(Theme.all, id: \.id) { option in
                    ThemeCard(option: option, selected: option.id == theme.id) { choose(option) }
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Theme")
        }
    }

    private func choose(_ option: Theme) {
        guard option.id != themeID else { return }
        // Before saving: the tabs rebuild on the change and their new navigation bars read this.
        Theme.styleNavigationBars(option)
        themeID = option.id
    }

    private var shareCaptionSection: some View {
        Section {
            Toggle("Add caption when sharing", isOn: $shareCaption)
                .accessibilityIdentifier("settings.shareCaption")
            Picker("After the dot", selection: $captionDetail) {
                ForEach(ShareCaption.Detail.allCases) { Text($0.title).tag($0) }
            }
            .accessibilityIdentifier("settings.shareCaptionDetail")
            .disabled(!shareCaption)
            Text(shareCaption ? sampleCaption : "No caption")
                .font(.subheadline.italic())
                .foregroundStyle(theme.secondary)
                .accessibilityIdentifier("settings.shareCaptionPreview")
        } header: {
            // The caption reaches Messages, Mail and other apps that take text; not AirDrop or Save Image.
            Text("Share caption")
        }
    }

    /// The caption for a sample photo taken three years ago in Chiang Mai.
    private var sampleCaption: String {
        let taken = Calendar.current.date(byAdding: .year, value: -3, to: .now)
        return ShareCaption.text(detail: captionDetail, date: taken, place: "Chiang Mai")
    }
}

/// One theme choice (Settings and the intro's first page): a mini preview (backdrop, accent dot, sample headline),
/// and the name.
struct ThemeCard: View {
    let option: Theme
    let selected: Bool
    var idPrefix = "settings.theme"
    let onSelect: () -> Void
    @Environment(\.theme) private var current
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: onSelect) {
            // The preview runs edge to edge like a screenshot; the name sits below with room to breathe.
            VStack(alignment: .leading, spacing: 0) {
                preview
                Text(option.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(current.text)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(selected ? current.accent : current.secondary.opacity(0.25), lineWidth: selected ? 2.5 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("\(idPrefix).\(option.id)")
        .accessibilityLabel(option.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var preview: some View {
        ZStack(alignment: .topLeading) {
            ThemeBackground()
            Circle().fill(option.accent).frame(width: 10, height: 10).padding(8)
            if option.showsCat {
                CatFace().frame(width: 26).padding(6)
                    .frame(maxWidth: .infinity, alignment: .topTrailing)
            }
            Text("Memori")
                .font(option.headline(.headline).bold())
                .foregroundStyle(option.text)
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .frame(height: 64)
        .clipped()
        // The preview shows the theme as it will look, in its own colours.
        .environment(\.theme, option)
        .environment(\.colorScheme, option.forcesDark ? .dark : scheme)
    }
}

struct AchievementRow: View {
    @Environment(\.theme) private var theme
    let achievement: Achievement
    let unlockedAt: Date?
    let progress: Double

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: achievement.symbol)
                .font(.title2)
                .frame(width: 44, height: 44)
                .foregroundStyle(unlockedAt == nil ? theme.secondary : theme.amber)
                .background((unlockedAt == nil ? theme.secondary : theme.amber).opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(achievement.title).font(theme.headline(.headline)).foregroundStyle(theme.text)
                Text(achievement.detail).font(.caption).foregroundStyle(theme.secondary)
                if let unlockedAt {
                    Text(unlockedAt, format: .dateTime.day().month().year().locale(.appEnglish))
                        .font(.caption2).foregroundStyle(theme.secondary.opacity(0.8))
                } else {
                    ProgressView(value: progress)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading) // unlocked rows are shorter; keep them left-aligned
        .opacity(unlockedAt == nil ? 0.75 : 1)
    }
}
