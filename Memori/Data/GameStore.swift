import Foundation
import SwiftData
import MemoriKit

/// Owns the persisted `GameState` and surfaces milestone moments (toasts, petals) to the UI.
@Observable
final class GameStore {
    private let context: ModelContext
    private let stats: PlayerStats
    private(set) var state: GameState
    private(set) var unlocked: [String: Date] = [:]

    /// Achievements waiting to be shown as toasts, oldest first.
    var toastQueue: [Achievement] = []
    /// Bumped on each milestone unlock, to drop petals.
    private(set) var petalsTrigger = 0

    init(context: ModelContext) {
        self.context = context
        if let existing = try? context.fetch(FetchDescriptor<PlayerStats>()).first {
            stats = existing
            state = (try? JSONDecoder().decode(GameState.self, from: existing.stateData)) ?? GameState()
        } else {
            state = GameState()
            stats = PlayerStats(stateData: (try? JSONEncoder().encode(GameState())) ?? Data())
            context.insert(stats)
        }
        let stored = Dictionary(
            ((try? context.fetch(FetchDescriptor<UnlockedAchievement>())) ?? []).map { ($0.id, $0.date) },
            uniquingKeysWith: { a, _ in a }
        )
        unlocked = Achievements.filterUnlocked(stored)
    }

    /// The year a photo counts toward "Years visited"; nil when the date is missing or implausible.
    static func photoYear(for date: Date?) -> Int? {
        guard let date else { return nil }
        let year = Calendar.current.component(.year, from: date)
        return (1900...Calendar.current.component(.year, from: .now)).contains(year) ? year : nil
    }

    func swipe(_ decision: Decision, mode: DeckMode, photoYear: Int?) {
        GameEngine.swipe(&state, decision, mode: mode, photoYear: photoYear, at: .now)
        commit()
    }

    func undo(_ decision: Decision) {
        GameEngine.undo(&state, decision)
        commit()
    }

    func flip(from old: Decision) {
        GameEngine.flip(&state, from: old)
        commit()
    }

    func restoreFromTrash() {
        GameEngine.restoreFromTrash(&state)
        commit()
    }

    func confirmDeletion(_ records: [ReviewRecord]) {
        let bytes = records.reduce(Int64(0)) { $0 + $1.bytes }
        let videoBytes = records.filter(\.isVideo).reduce(Int64(0)) { $0 + $1.bytes }
        GameEngine.confirmDeletion(
            &state, count: records.count, bytes: bytes,
            screenshots: records.filter(\.isScreenshot).count,
            videoBytes: videoBytes, at: .now
        )
        commit()
    }

    func monthCleared(_ month: MonthKey) {
        GameEngine.markMonthCleared(&state, month)
        commit()
    }

    func recordLike() {
        GameEngine.recordLike(&state)
        commit()
    }

    func recordShared() {
        GameEngine.recordShared(&state)
        commit()
    }

    func recordCollected() {
        GameEngine.recordCollected(&state)
        commit()
    }

    func resolveDuplicateGroup() {
        GameEngine.resolveDuplicateGroup(&state)
        commit()
    }

    func yearCleared(_ year: Int) {
        GameEngine.markYearCleared(&state, year)
        commit()
    }

    /// Restore from backup: take the backed-up progress wholesale.
    func replace(with restored: GameState, unlocked restoredUnlocked: [String: Date]) {
        state = restored
        for (id, date) in Achievements.filterUnlocked(restoredUnlocked) where unlocked[id] == nil {
            unlocked[id] = date
            context.insert(UnlockedAchievement(id: id, date: date))
        }
        stats.stateData = (try? JSONEncoder().encode(state)) ?? stats.stateData
    }

    func celebrate() {
        if UserDefaults.standard.bool(forKey: SettingKey.effects, default: true) { petalsTrigger += 1 }
    }

    private func commit() {
        let fresh = Achievements.newlyUnlocked(state, alreadyUnlocked: Set(unlocked.keys))
        for a in fresh {
            unlocked[a.id] = .now
            context.insert(UnlockedAchievement(id: a.id, date: .now))
            toastQueue.append(a)
        }
        if !fresh.isEmpty { celebrate() }
        stats.stateData = (try? JSONEncoder().encode(state)) ?? stats.stateData
    }
}
