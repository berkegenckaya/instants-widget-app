import Photos
import UIKit
import Observation

/// Loads a handful of the user's most recent camera-roll photos for the
/// stacked recents picker (see CLAUDE.md "Design" for the spec). Requires
/// Photos read access — the Simulator ships a small synthetic photo
/// library, so this is testable there too, unlike the live camera.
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

        var items: [RecentPhoto] = []
        for index in 0..<min(limit, result.count) {
            let asset = result.object(at: index)
            if let image = await thumbnail(for: asset) {
                items.append(RecentPhoto(id: asset.localIdentifier, asset: asset, thumbnail: image))
            }
        }
        thumbnails = items
    }

    func fullImage(for asset: PHAsset) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            imageManager.requestImage(
                for: asset,
                targetSize: PHImageManagerMaximumSize,
                contentMode: .aspectFit,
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
