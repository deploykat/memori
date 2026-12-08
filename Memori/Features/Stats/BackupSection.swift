import SwiftUI
import MemoriKit
import UniformTypeIdentifiers

/// Settings rows for the iCloud Drive backup.
struct BackupSection: View {
    @Environment(BackupService.self) private var backup
    @Environment(ReviewStore.self) private var reviews
    @Environment(GameStore.self) private var game
    @Environment(BookmarkStore.self) private var bookmarks
    @Environment(\.theme) private var theme

    @State private var pickingFolder = false
    @State private var pickingBackup = false
    @State private var pending: BackupSnapshot?
    @State private var message: String?

    var body: some View {
        @Bindable var backup = backup
        Section {
            Toggle("iCloud Backup", isOn: Binding(
                get: { backup.autoEnabled },
                set: { on in
                    backup.autoEnabled = on
                    if on && !backup.hasFolder { pickingFolder = true }
                }
            ))
            .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result {
                    backup.setFolder(url)
                    Task { await backup.backupNow() }
                } else if !backup.hasFolder {
                    backup.autoEnabled = false
                }
            }

            if backup.autoEnabled {
                Button {
                    pickingFolder = true
                } label: {
                    LabeledContent("Location", value: backup.hasFolder ? "iCloud Drive › \(backup.folderName ?? "")" : "Choose…")
                }

                Button {
                    Task { await backup.backupNow() }
                } label: {
                    HStack {
                        Text("Back Up Now")
                        Spacer()
                        if backup.isWorking {
                            ProgressView()
                        } else if let last = backup.lastBackup {
                            Text(last, format: .relative(presentation: .named))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(!backup.hasFolder || backup.isWorking)
            }

            Button("Restore from Backup…") { pickingBackup = true }
                .disabled(backup.isWorking)
                .fileImporter(isPresented: $pickingBackup, allowedContentTypes: [.json]) { result in
                    guard case .success(let url) = result else { return }
                    do { pending = try backup.read(url) } catch { message = "Couldn't read backup: \(error.localizedDescription)" }
                }

            if let error = backup.lastError {
                Text(error).font(.footnote).foregroundStyle(theme.deleteTint)
            }
        } header: {
            // Turn on and pick iCloud Drive once: Memori makes a `BackupService.folderTitle` folder there and saves
            // `BackupSnapshot.fileName` whenever the app goes to the background (at most every 10 minutes).
            // On a new iPhone, restore from that file; photos are matched through iCloud Photos.
            Text("Backup")
        }
        .alert("Restore Backup?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { snapshot in
            Button("Restore", role: .destructive) {
                Task {
                    let summary = await backup.restore(snapshot, reviews: reviews, game: game, bookmarks: bookmarks)
                    message = "Restored \(plural(summary.restored, "photo decision"))" + (summary.skipped > 0 ? ", \(summary.skipped) not found on this device." : ".")
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { snapshot in
            Text("Backup from \(snapshot.createdAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(.appEnglish))) with \(plural(snapshot.reviews.count, "photo decision")) and \(snapshot.game.totalSwipes) memories revisited. Your current progress will be replaced.")
        }
        .alert("Backup", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }
}
