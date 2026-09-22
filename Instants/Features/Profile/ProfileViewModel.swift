import Foundation
import InstantsKit
import Observation

@MainActor
@Observable
final class ProfileViewModel {
    private(set) var profile: Profile?
    private(set) var instants: [Instant] = []
    private(set) var signedURLs: [UUID: URL] = [:]
    var isLoading = false
    var errorMessage: String?

    /// Current instant is just the newest of `instants` — same "latest
    /// wins" rule the widget uses, see FriendInstantsSyncService.
    var current: Instant? { instants.first }
    var history: [Instant] { Array(instants.dropFirst()) }

    func load() async {
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }
        do {
            async let fetchedProfile = ProfileRepository.shared.fetchOwnProfile()
            async let fetchedInstants = InstantRepository.shared.fetchMyInstants()
            let (profileResult, instantsResult) = try await (fetchedProfile, fetchedInstants)
            profile = profileResult
            instants = instantsResult
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Signed URLs are fetched lazily per row (as it scrolls into view)
    /// and cached for this screen's lifetime rather than all upfront —
    /// cheap for a handful of instants, avoids a burst of Storage calls
    /// for someone with a long history.
    func signedURL(for instant: Instant) async -> URL? {
        if let cached = signedURLs[instant.id] { return cached }
        guard let url = try? await InstantRepository.shared.signedURL(for: instant) else { return nil }
        signedURLs[instant.id] = url
        return url
    }
}
