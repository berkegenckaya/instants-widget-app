import Photos
import UIKit
import Observation

/// Loads a handful of the user's most recent camera-roll photos for the
/// stacked recents picker (see CLAUDE.md "Design" for the spec). Requires
/// Photos read access. Verify this on a real device, not the Simulator —
/// see CLAUDE.md changelog for a Simulator-specific PHImageManager bug
/// that makes every photo request fail there regardless of app code.
@MainActor
@Observable
final class RecentPhotosProvider {
    struct RecentPhoto: Identifiable {
        let id: String
        let asset: PHAsset
        let thumbnail: UIImage
    }

    private(set) var thumbnails: [RecentPhoto] = []
    private let imageManager = PHImageManager.default()

    func requestAccessAndLoad(limit: Int = 4) async {
        let status = await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { continuation.resume(returning: $0) }
        }
        guard status == .authorized || status == .limited else { return }

        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: .image, options: options)

        // Walk newest-first until we have `limit` photos that actually
        // resolved, rather than stopping after exactly `limit` attempts.
        // A single asset can fail to produce an image (an iCloud asset
        // not yet downloaded, or — as hit during development, see
        // CLAUDE.md changelog — a Simulator-seeded test image with no
        // resolvable resource) without that breaking the whole picker.
        var items: [RecentPhoto] = []
        var index = 0
        while items.count < limit && index < result.count {
            let asset = result.object(at: index)
            if let image = await thumbnail(for: asset) {
                items.append(RecentPhoto(id: asset.localIdentifier, asset: asset, thumbnail: image))
            }
            index += 1
        }
        thumbnails = items
    }

    func fullImage(for asset: PHAsset) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            // Only as large as an instant is ever uploaded (the short
            // side must cover the square crop) — requesting
            // PHImageManagerMaximumSize decoded a full 12-48MP original
            // just to throw most of it away.
            imageManager.requestImage(
                for: asset,
                targetSize: CGSize(width: InstantImageSpec.maxDimension, height: InstantImageSpec.maxDimension),
                contentMode: .aspectFill,
                options: options
            ) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    private func thumbnail(for asset: PHAsset) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .fastFormat
            options.isNetworkAccessAllowed = true
            imageManager.requestImage(
                for: asset,
                targetSize: CGSize(width: 300, height: 300),
                contentMode: .aspectFill,
                options: options
            ) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }
}
