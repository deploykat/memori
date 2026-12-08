import MemoriKit
import Photos
import SwiftUI
import UIKit

/// Video trims / compressions running in the background, so the deck stays usable while they export.
/// The original is swiped away as a delete right away; if the edit fails it's switched back to keep,
/// and deleting waits for any edit still reading the original.
@Observable
final class EditJobs {
    static let shared = EditJobs()

    struct Job: Identifiable {
        let id = UUID()
        let originalID: String
        let kind: VideoEdit
        var progress: Double = 0
    }

    private(set) var jobs: [Job] = []
    /// Screens that show the progress inline (the swipe deck); the floating pill hides while any is open.
    var inlineHosts = 0
    private var running: [String: Task<Bool, Never>] = [:]

    /// Wired up at launch (keeps this type free of init-time dependencies).
    var reviews: ReviewStore?
    var toasts: ToastCenter?

    func isEditing(_ assetID: String) -> Bool { running[assetID] != nil }

    func start(_ kind: VideoEdit, asset: PHAsset,
               work: @escaping @Sendable (_ progress: @escaping @Sendable (Double) -> Void) async throws -> VideoEditor.Output) {
        let originalID = asset.localIdentifier
        let job = Job(originalID: originalID, kind: kind)
        jobs.append(job)
        // Ask iOS for extra time if the app goes to the background mid-export.
        let background = UIApplication.shared.beginBackgroundTask(withName: "video-\(kind.rawValue)")
        running[originalID] = Task {
            defer {
                jobs.removeAll { $0.id == job.id }
                running[originalID] = nil
                UIApplication.shared.endBackgroundTask(background)
            }
            do {
                let output = try await work { p in
                    Task { @MainActor in
                        if let i = self.jobs.firstIndex(where: { $0.id == job.id }) { self.jobs[i].progress = p }
                    }
                }
                finished(kind, output)
                return true
            } catch {
                failed(kind, originalID: originalID, error: error)
                return false
            }
        }
    }

    /// Waits for edits of `ids` to finish; returns the ids whose edit failed (now kept, so don't delete them).
    func waitForEdits(of ids: some Sequence<String>) async -> Set<String> {
        var failed = Set<String>()
        for id in ids {
            if let task = running[id], await !task.value { failed.insert(id) }
        }
        return failed
    }

    private func finished(_ kind: VideoEdit, _ output: VideoEditor.Output) {
        // The edited copy counts as kept so it doesn't show up for swiping again.
        let copies = PHAsset.fetchAssets(withLocalIdentifiers: output.newAssetIDs, options: nil)
        copies.enumerateObjects { copy, _, _ in self.reviews?.record(copy, decision: .keep) }
        Haptics.success()
        if kind == .split {
            toasts?.show("Split into \(output.newAssetIDs.count) clips")
            return
        }
        let saved = output.bytesBefore - output.bytesAfter
        toasts?.show(saved > 0 ? "\(kind.pastTense) copy saved · \(Bytes.format(saved)) smaller" : "\(kind.pastTense) copy saved")
    }

    private func failed(_ kind: VideoEdit, originalID: String, error: Error) {
        // Put the original back to "keep" so it can't be deleted without its edited copy.
        if let record = try? reviews?.record(for: originalID), record.decision == .delete, record.deletedAt == nil {
            reviews?.flip(record)
        }
        Haptics.warning()
        toasts?.show("\(kind.title) failed: \(error.localizedDescription) The original was kept.")
    }
}

/// Floating pill above the tab bar while edits run (hidden on screens that show `EditJobsPill` inline).
struct EditJobsBar: View {
    @Environment(EditJobs.self) private var edits

    var body: some View {
        VStack {
            Spacer()
            if edits.inlineHosts == 0, !edits.jobs.isEmpty {
                EditJobsPill()
                    .padding(.bottom, 96)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: edits.jobs.map(\.id))
        .allowsHitTesting(false)
    }
}

/// "Trimming… 42%" capsule; empty when nothing is running.
struct EditJobsPill: View {
    @Environment(EditJobs.self) private var edits

    var body: some View {
        if let job = edits.jobs.first {
            HStack(spacing: 8) {
                ProgressView().controlSize(.mini)
                Text(label(job)).font(.footnote.weight(.medium).monospacedDigit())
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("edit.progress")
        }
    }

    private func label(_ job: EditJobs.Job) -> String {
        let verb = job.kind.progressive
        let more = edits.jobs.count > 1 ? " (+\(edits.jobs.count - 1))" : ""
        return "\(verb)… \(Int(job.progress * 100))%\(more)"
    }
}
