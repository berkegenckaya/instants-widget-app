import Foundation
import ImageIO

#if canImport(UIKit)
import UIKit
#endif

/// Caches friends' instant photos as files inside the shared App Group
/// container, so the widget's timeline provider can render instantly from
/// disk instead of making its own network call on every reload (widgets
/// have a tight execution/memory budget — see plan's "Update Flow").
public enum ImageCache {
    private static var directory: URL {
        let url = AppGroupStore.containerURL.appendingPathComponent("InstantImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Deterministic per-instant file name — an instant id only changes
    /// when a friend posts a genuinely new instant, so this doubles as a
    /// stable cache key: a file already present under this name means
    /// "already downloaded, nothing's changed" (see
    /// `FriendInstantsSyncService.downloadAndCache`'s cache-hit skip).
    public static func fileName(forInstantID instantID: UUID) -> String {
        "\(instantID.uuidString).jpg"
    }

    /// Writes image data to the shared container and returns the file name
    /// to store on a `FriendInstant.cachedImageFileName`.
    @discardableResult
    public static func store(_ data: Data, forInstantID instantID: UUID) throws -> String {
        let fileName = fileName(forInstantID: instantID)
        let fileURL = directory.appendingPathComponent(fileName)
        try data.write(to: fileURL, options: .atomic)
        return fileName
    }

    public static func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    public static func url(forFileName fileName: String) -> URL {
        directory.appendingPathComponent(fileName)
    }

    #if canImport(UIKit)
    /// Decodes a downsampled copy straight from disk. Widgets have a small
    /// memory budget — decoding several full-size cached photos (up to
    /// 1600px) at once can get the extension killed, so widget views use
    /// this instead of `UIImage(data:)`.
    public static func thumbnail(forFileName fileName: String, maxPixel: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url(forFileName: fileName) as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cgImage)
    }
    #endif

    public static func data(forFileName fileName: String) -> Data? {
        try? Data(contentsOf: url(forFileName: fileName))
    }
}
