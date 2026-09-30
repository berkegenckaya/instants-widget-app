import SwiftUI
import UIKit
import InstantsKit

/// In-memory cache of downsampled decodes of App Group–cached photos,
/// keyed by file name + target size. File names are per-instant ids
/// (`ImageCache.fileName(forInstantID:)`), so a key never goes stale.
@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 120
    }

    func image(fileName: String, maxPixel: CGFloat) -> UIImage? {
        cache.object(forKey: key(fileName, maxPixel))
    }

    func store(_ image: UIImage, fileName: String, maxPixel: CGFloat) {
        cache.setObject(image, forKey: key(fileName, maxPixel))
    }

    private func key(_ fileName: String, _ maxPixel: CGFloat) -> NSString {
        "\(fileName)@\(Int(maxPixel))" as NSString
    }
}

/// A friend's cached instant photo (from the App Group `ImageCache`),
/// decoded *downsampled* and *off the main thread*. The Social grid and
/// the full-screen viewer used to read the file and decode the full JPEG
/// synchronously inside `body` — on every re-render, on the main thread.
struct CachedPhotoView: View {
    let fileName: String?
    /// Longest side to decode at, in pixels.
    let maxPixel: CGFloat
    var contentMode: ContentMode = .fill
    var placeholder: Color = Theme.slate

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder
            }
        }
        .task(id: fileName) {
            await load()
        }
    }

    private func load() async {
        guard let fileName else {
            image = nil
            return
        }
        if let cached = ThumbnailCache.shared.image(fileName: fileName, maxPixel: maxPixel) {
            image = cached
            return
        }
        let maxPixel = maxPixel
        let decoded = await Task.detached(priority: .userInitiated) {
            ImageCache.thumbnail(forFileName: fileName, maxPixel: maxPixel)
        }.value
        guard let decoded else { return }
        ThumbnailCache.shared.store(decoded, fileName: fileName, maxPixel: maxPixel)
        image = decoded
    }
}
