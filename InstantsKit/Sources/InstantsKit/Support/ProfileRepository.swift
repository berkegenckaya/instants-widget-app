import Foundation
import Supabase

public enum ProfileRepositoryError: Error {
    case usernameTaken
    case notSignedIn
}

/// Reads/writes the `profiles` table. Kept separate from `AuthService`
/// because "who is signed in" and "what's their profile data" are
/// different concerns — auth works with zero profile rows (e.g. right
/// after first sign-in, before username claim).
public final class ProfileRepository: Sendable {
    public static let shared = ProfileRepository()

    private var client: SupabaseClient { SupabaseService.shared.client }

    private init() {}

    /// `nil` means "signed in, but no profile row yet" (needs a username);
    /// a thrown error means the fetch itself failed (offline, server
    /// error). Those two used to be indistinguishable — `.single()` throws
    /// for zero rows too — which is how a network hiccup sent existing
    /// users to the username-claim screen.
    public func fetchOwnProfile() async throws -> Profile? {
        guard let userID = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        let rows: [Profile] = try await client
            .from("profiles")
            .select()
            .eq("id", value: userID)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    /// Claims a username for the signed-in user by inserting their
    /// `profiles` row. Relies on the table's `unique` constraint on
    /// `username` — a Postgres unique-violation is surfaced here as
    /// `.usernameTaken` rather than a raw Postgres error.
    @discardableResult
    public func claimUsername(_ username: String) async throws -> Profile {
        guard let userID = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        do {
            let profile = Profile(id: userID, username: username)
            let saved: Profile = try await client
                .from("profiles")
                .insert(profile)
                .select()
                .single()
                .execute()
                .value
            // Best-effort — the default group is also lazily created by
            // ensureDefaultGroup() wherever it's actually needed (e.g.
            // the capture flow), so a transient failure here isn't fatal
            // to finishing sign-up.
            _ = try? await GroupRepository.shared.ensureDefaultGroup()
            return saved
        } catch let error as PostgrestError where error.code == "23505" {
            throw ProfileRepositoryError.usernameTaken
        }
    }

    /// Updates the editable profile fields. Username collisions surface
    /// as `.usernameTaken`, same as `claimUsername`.
    @discardableResult
    public func updateProfile(username: String, displayName: String?) async throws -> Profile {
        guard let userID = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        // Encodes nil as an explicit JSON null (the synthesized Encodable
        // would omit it, so clearing the display name would silently do
        // nothing).
        struct Payload: Encodable {
            let username: String
            let display_name: String?
            enum CodingKeys: String, CodingKey { case username, display_name }
            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(username, forKey: .username)
                try container.encode(display_name, forKey: .display_name)
            }
        }
        do {
            return try await client
                .from("profiles")
                .update(Payload(username: username, display_name: displayName))
                .eq("id", value: userID)
                .select()
                .single()
                .execute()
                .value
        } catch let error as PostgrestError where error.code == "23505" {
            throw ProfileRepositoryError.usernameTaken
        }
    }

    /// Sets (or clears, with nil) the mood emoji.
    @discardableResult
    public func updateMood(_ emoji: String?) async throws -> Profile {
        guard let userID = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        struct Payload: Encodable {
            let mood_emoji: String?
            enum CodingKeys: String, CodingKey { case mood_emoji }
            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(mood_emoji, forKey: .mood_emoji)
            }
        }
        return try await client
            .from("profiles")
            .update(Payload(mood_emoji: emoji))
            .eq("id", value: userID)
            .select()
            .single()
            .execute()
            .value
    }

    /// Uploads a new avatar (caller downsizes to ~512px JPEG) and points
    /// the profile at it. Path components are lowercased — the Storage
    /// RLS compares the first folder to `auth.uid()::text`, which is
    /// always lowercase (see `InstantRepository.postInstant`).
    @discardableResult
    public func uploadAvatar(_ jpegData: Data) async throws -> Profile {
        guard let userID = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        let previous = try? await fetchOwnProfile()?.avatarURL
        let path = "\(userID.uuidString.lowercased())/\(UUID().uuidString.lowercased()).jpg"
        _ = try await client.storage.from(AvatarURLCache.bucket).upload(
            path,
            data: jpegData,
            options: FileOptions(contentType: "image/jpeg")
        )
        let profile = try await setAvatarPath(path, userID: userID)
        if let previous { _ = try? await client.storage.from(AvatarURLCache.bucket).remove(paths: [previous]) }
        return profile
    }

    @discardableResult
    public func removeAvatar() async throws -> Profile {
        guard let userID = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        let previous = try? await fetchOwnProfile()?.avatarURL
        let profile = try await setAvatarPath(nil, userID: userID)
        if let previous { _ = try? await client.storage.from(AvatarURLCache.bucket).remove(paths: [previous]) }
        return profile
    }

    private func setAvatarPath(_ path: String?, userID: UUID) async throws -> Profile {
        struct Payload: Encodable {
            let avatar_url: String?
            enum CodingKeys: String, CodingKey { case avatar_url }
            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(avatar_url, forKey: .avatar_url)
            }
        }
        return try await client
            .from("profiles")
            .update(Payload(avatar_url: path))
            .eq("id", value: userID)
            .select()
            .single()
            .execute()
            .value
    }

    public func searchUsernames(matching query: String) async throws -> [Profile] {
        guard !query.isEmpty else { return [] }
        return try await client
            .from("profiles")
            .select()
            .ilike("username", pattern: "%\(query)%")
            .limit(20)
            .execute()
            .value
    }
}
