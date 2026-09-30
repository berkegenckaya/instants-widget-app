import Foundation
import Supabase

/// Signed URLs for avatar photos in the private `avatars` bucket, cached
/// in memory so a list of friends doesn't re-sign the same path per row.
public actor AvatarURLCache {
    public static let shared = AvatarURLCache()
    static let bucket = "avatars"

    private var entries: [String: (url: URL, expires: Date)] = [:]

    private init() {}

    public func url(for path: String) async -> URL? {
        if let entry = entries[path], entry.expires > .now { return entry.url }
        guard let url = try? await SupabaseService.shared.client.storage
            .from(Self.bucket)
            .createSignedURL(path: path, expiresIn: 3600) else { return nil }
        entries[path] = (url, Date().addingTimeInterval(3000))
        return url
    }
}
