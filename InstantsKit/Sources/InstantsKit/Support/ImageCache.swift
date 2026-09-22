import Foundation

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

    /// Writes image data to the shared container and returns the file name
    /// to store on a `FriendInstant.cachedImageFileName`.
    @discardableResult
    public static func store(_ data: Data, forInstantID instantID: UUID) throws -> String {
        let fileName = "\(instantID.uuidString).jpg"
        let fileURL = directory.appendingPathComponent(fileName)
        try data.write(to: fileURL, options: .atomic)
        return fileName
    }

    public static func url(forFileName fileName: String) -> URL {
        directory.appendingPathComponent(fileName)
    }

    public static func data(forFileName fileName: String) -> Data? {
        try? Data(contentsOf: url(forFileName: fileName))
    }
}
