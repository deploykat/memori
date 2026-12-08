import Foundation
import Observation
import StoreKit

/// The one-time "Supporter Pack" purchase (StoreKit 2, non-consumable).
/// The entitlement is cached in UserDefaults so a launch without network keeps it unlocked.
@Observable
final class SupporterStore {
    nonisolated static let productID = "com.deploykat.memori.supporter"

    private(set) var isSupporter: Bool
    var product: Product?
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    /// The real, StoreKit-derived entitlement (the debug override only changes what the app reports).
    @ObservationIgnored private var entitled: Bool

    /// Readable from any isolation. In DEBUG, `-debugSupporter YES|NO` wins over the real entitlement.
    nonisolated static var cachedIsSupporter: Bool {
        #if DEBUG
        if let forced = UserDefaults.standard.object(forKey: "debugSupporter") as? Bool { return forced }
        if let s = UserDefaults.standard.string(forKey: "debugSupporter") { return ["YES", "TRUE", "1"].contains(s.uppercased()) }
        #endif
        return UserDefaults.standard.bool(forKey: SettingKey.supporterOwned)
            || UserDefaults.standard.bool(forKey: SettingKey.betaBuild)
    }

    /// v1 keeps videos free to grow the user base: the pack carries only the app icons and the galaxy star.
    /// Set to true to put videos behind the pack again (every lock reads `hasVideos` / `cachedHasVideos`).
    nonisolated static let videosNeedPack = false
    nonisolated static var cachedHasVideos: Bool { !videosNeedPack || cachedIsSupporter }
    var hasVideos: Bool { !Self.videosNeedPack || isSupporter }

    init() {
        let cached = UserDefaults.standard.bool(forKey: SettingKey.supporterOwned)
        entitled = cached
        isSupporter = Self.cachedIsSupporter
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(result)
            }
        }
    }

    deinit { updatesTask?.cancel() }

    /// Loads the product and re-checks current entitlements.
    func load() async {
        await checkBetaBuild()
        if product == nil {
            product = try? await Product.products(for: [Self.productID]).first
        }
        await refreshEntitlement()
    }

    /// Buys the pack. True when the pack is owned afterwards.
    func purchase() async -> Bool {
        if product == nil { await load() }
        guard let product else { return false }
        guard let result = try? await product.purchase() else { return false }
        if case .success(let verification) = result {
            await handle(verification)
        }
        return entitled
    }

    /// Asks the App Store to sync purchases, then re-reads the entitlements.
    func restore() async {
        try? await AppStore.sync()
        await refreshEntitlement()
    }

    /// The App Store-signed transaction (JWS) of the pack purchase, attached to the galaxy star as proof. Nil when the
    /// pack isn't really owned (e.g. only forced with `-debugSupporter`).
    nonisolated static func purchaseProof() async -> String? {
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == productID, t.revocationDate == nil {
                return result.jwsRepresentation
            }
        }
        return nil
    }

    /// TestFlight builds get the pack for free. The TestFlight binary is the one that ships to the App Store, so this is
    /// a runtime check: App Store installs report `.production` and clear the flag. Offline (check fails) keeps the last value.
    private func checkBetaBuild() async {
        guard let result = try? await AppTransaction.shared else { return }
        let beta: Bool
        switch result {
        case .verified(let t): beta = t.environment == .sandbox
        case .unverified: beta = false
        }
        UserDefaults.standard.set(beta, forKey: SettingKey.betaBuild)
        isSupporter = Self.cachedIsSupporter
    }

    private func refreshEntitlement() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == Self.productID, t.revocationDate == nil {
                owned = true
            }
        }
        apply(owned)
    }

    private func handle(_ result: VerificationResult<Transaction>) async {
        guard case .verified(let t) = result, t.productID == Self.productID else { return }
        apply(t.revocationDate == nil)
        await t.finish()
    }

    private func apply(_ owned: Bool) {
        entitled = owned
        UserDefaults.standard.set(owned, forKey: SettingKey.supporterOwned)
        isSupporter = Self.cachedIsSupporter
    }
}
