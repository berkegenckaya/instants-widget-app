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

    public func fetchOwnProfile() async throws -> Profile? {
        guard let userID = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        return try await client
            .from("profiles")
            .select()
            .eq("id", value: userID)
            .single()
            .execute()
            .value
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
