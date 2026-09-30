import Foundation
import UIKit
import InstantsKit

/// On-disk cache of the signed-in user's *own* instant photos, for the
/// Calendar tab. Those used to load through `AsyncImage` from a signed
/// URL — full size even for a 44pt day cell, and re-downloaded every
/// session because a fresh signed URL defeats `URLCache`. Keyed by
/// instant id, which never changes, so a hit is never stale.
///
/// Deliberately app-local (Caches directory), not the App Group
/// `ImageCache`: the widget never shows your own photos, and the system
/// may purge Caches under disk pressure — the next view just re-downloads.
enum OwnPhotoCache {
    private static var directory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("OwnInstants", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func fileURL(for instantID: UUID) -> URL {
        directory.appendingPathComponent("\(instantID.uuidString).jpg")
    }

    static func contains(_ instantID: UUID) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(for: instantID).path)
    }

    /// Called right after a successful post with the exact bytes that
    /// were uploaded, so the Calendar never has to download your newest
    /// photo at all.
    static func store(_ data: Data, for instantID: UUID) {
        try? data.write(to: fileURL(for: instantID), options: .atomic)
    }

    static func remove(_ instantID: UUID) {
        try? FileManager.default.removeItem(at: fileURL(for: instantID))
    }

    /// On sign-out / account deletion.
    static func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Downsampled decode, off the main thread.
    static func thumbnail(for instantID: UUID, maxPixel: CGFloat) async -> UIImage? {
        let url = fileURL(for: instantID)
        return await Task.detached(priority: .userInitiated) {
            ImageCache.thumbnail(at: url, maxPixel: maxPixel)
        }.value
    }
}
