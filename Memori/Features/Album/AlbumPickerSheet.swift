import Photos
import SwiftUI

/// Pick an album for one photo: recent albums first, then the rest, then "New album…".
/// The picker adds the photo to the chosen album itself, then reports back and closes.
struct AlbumPickerSheet: View {
    let asset: PHAsset
    var onFiled: (PhotoLibraryService.Album) -> Void = { _ in }
    var onFailed: (PhotoLibraryService.Album) -> Void = { _ in }

    @Environment(PhotoLibraryService.self) private var library
    @Environment(AlbumStore.self) private var albumStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    @State private var albums: [PhotoLibraryService.Album] = []
    @State private var isAdding = false
    @State private var askingName = false
    @State private var newName = ""
    #if DEBUG
    @State private var counts: [String: Int] = [:]
    #endif

    private var recentAlbums: [PhotoLibraryService.Album] {
        albumStore.recent.compactMap { id in albums.first { $0.id == id } }
    }

    private var otherAlbums: [PhotoLibraryService.Album] {
        let recentIDs = Set(albumStore.recent)
        return albums.filter { !recentIDs.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("File into an album")
                    .font(theme.headline(.headline).weight(.bold))
                Spacer()
                if isAdding { ProgressView().padding(.trailing, 8) }
                Button("Cancel") { dismiss() }
                    .disabled(isAdding)
                    .accessibilityIdentifier("albumPicker.cancel")
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 12)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(recentAlbums) { row($0, symbol: "clock.arrow.circlepath") }
                    if !recentAlbums.isEmpty, !otherAlbums.isEmpty {
                        Divider().padding(.vertical, 6)
                    }
                    ForEach(otherAlbums) { row($0, symbol: "rectangle.stack") }
                    if !albums.isEmpty { Divider().padding(.vertical, 6) }
                    Button {
                        newName = ""
                        askingName = true
                    } label: {
                        rowLabel("New album…", symbol: "plus.rectangle.on.rectangle", tint: theme.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("albumPicker.new")
                }
                .padding(.horizontal, 12)
            }
        }
        .foregroundStyle(theme.text)
        .disabled(isAdding)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("albumPicker")
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(theme.background)
        .interactiveDismissDisabled(isAdding)
        .alert("New album", isPresented: $askingName) {
            TextField("Album name", text: $newName)
                .accessibilityIdentifier("albumPicker.newName")
            Button("Cancel", role: .cancel) {}
            Button("Create") { create() }
        }
        .task {
            albums = library.userAlbums()
            #if DEBUG
            counts = Dictionary(uniqueKeysWithValues: albums.map { ($0.id, PhotoLibraryService.assetCount(inAlbum: $0.id)) })
            #endif
        }
    }

    private func row(_ album: PhotoLibraryService.Album, symbol: String) -> some View {
        Button { pick(album) } label: {
            rowLabel(album.title, symbol: symbol, tint: theme.albumTint)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("albumPicker.row.\(album.title)")
        #if DEBUG
        .accessibilityValue("\(counts[album.id] ?? 0)")
        #endif
    }

    private func rowLabel(_ title: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
            Text(title).font(.body).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func pick(_ album: PhotoLibraryService.Album) {
        guard !isAdding else { return }
        isAdding = true
        let id = asset.localIdentifier
        Task {
            do {
                try await albumStore.file(asset: id, into: album)
                Haptics.success()
                onFiled(album)
            } catch {
                onFailed(album)
            }
            dismiss()
        }
    }

    private func create() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !isAdding else { return }
        isAdding = true
        Task {
            do {
                let album = try await PhotoLibraryService.createAlbum(named: name)
                isAdding = false
                pick(album)
            } catch {
                isAdding = false
                onFailed(PhotoLibraryService.Album(id: "", title: name))
                dismiss()
            }
        }
    }
}
