import Photos

enum AssetSize {
    /// On-disk size of each asset, summing all resources (e.g. a Live Photo's still + video).
    @concurrent
    nonisolated static func bytes(for ids: [String]) async -> [String: Int64] {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var out: [String: Int64] = [:]
        for i in 0..<assets.count {
            let asset = assets.object(at: i)
            out[asset.localIdentifier] = PHAssetResource.assetResources(for: asset).reduce(0) { sum, res in
                sum + ((res.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0)
            }
        }
        return out
    }
}
