import Foundation
import Supabase

/// Posts and reads `instants` rows + their Storage objects.
public final class InstantRepository: Sendable {
    public static let shared = InstantRepository()

    private var client: SupabaseClient { SupabaseService.shared.client }
    private static let bucket = "instant-photos"

    private init() {}

    private struct NewInstantPayload: Encodable {
        let user_id: UUID
        let storage_path: String
        let caption: String?
        /// Nil for all three when posting without styling (or retrying
        /// against a database that doesn't have migration 00020 yet) —
        /// omitted from the JSON entirely then (synthesized `Encodable`
        /// skips nil), so the request is valid on either schema.
        var caption_kind: String?
        var caption_color: String?
        var caption_rating: Int?
    }

    private struct NewSharePayload: Encodable {
        let instant_id: UUID
        let group_id: UUID
    }

    /// Uploads a photo as a new instant, shared to exactly the groups
    /// passed in `groupIDs` — this is the audience-control mechanism
    /// (see migration `00006` and CLAUDE.md's Friend Groups changelog
    /// entry): nobody sees it unless they're a member of one of these
    /// groups. Every post is kept — v1 briefly deleted the previous
    /// instant on each new post; changed so a user's past instants stay
    /// visible as history (see `fetchMyInstants`) instead of being
    /// discarded. The widget/friend view still only ever shows the
    /// *latest visible* one per person — see `FriendInstantsSyncService`.
    @discardableResult
    public func postInstant(
        imageData: Data,
        caption: String?,
        captionStyle: CaptionStyle? = nil,
        groupIDs: [UUID]
    ) async throws -> Instant {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }

        // Storage RLS policies compare the path's first folder component
        // to `auth.uid()::text`, which Postgres always renders lowercase
        // — but Foundation's `UUID.uuidString` always renders uppercase,
        // regardless of the case it was parsed from. Uploading with the
        // uppercase form silently fails every RLS check that expects
        // lowercase, so both halves of the path are lowercased here.
        let path = "\(me.uuidString.lowercased())/\(UUID().uuidString.lowercased()).jpg"
        _ = try await client.storage.from(Self.bucket).upload(
            path,
            data: imageData,
            options: FileOptions(contentType: "image/jpeg")
        )

        // The three writes (upload, row, shares) aren't one transaction,
        // so a failure part-way undoes the earlier steps. Before, a failed
        // share insert left an instant nobody could see; the user retried
        // and ended up with a duplicate post (and a failed row insert left
        // an orphaned file in Storage).
        let trimmedCaption = caption.map { Instant.clampedCaption($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        var payload = NewInstantPayload(
            user_id: me,
            storage_path: path,
            caption: (trimmedCaption?.isEmpty ?? true) ? nil : trimmedCaption
        )
        if let captionStyle {
            payload.caption_kind = captionStyle.kind.rawValue
            payload.caption_color = captionStyle.kind == .text ? captionStyle.color.rawValue : nil
            payload.caption_rating = captionStyle.kind == .review ? captionStyle.rating : nil
        }
        let inserted: Instant
        do {
            inserted = try await insertInstant(payload)
        } catch let error as PostgrestError where error.code == "PGRST204" && captionStyle != nil {
            // "Column not found": migration 00020 isn't applied yet. Post
            // with the caption as plain text rather than failing.
            payload.caption_kind = nil
            payload.caption_color = nil
            payload.caption_rating = nil
            do {
                inserted = try await insertInstant(payload)
            } catch {
                _ = try? await client.storage.from(Self.bucket).remove(paths: [path])
                throw error
            }
        } catch {
            _ = try? await client.storage.from(Self.bucket).remove(paths: [path])
            throw error
        }

        if !groupIDs.isEmpty {
            let shares = groupIDs.map { NewSharePayload(instant_id: inserted.id, group_id: $0) }
            do {
                _ = try await client.from("instant_shares").insert(shares).execute()
            } catch {
                _ = try? await client.from("instants").delete().eq("id", value: inserted.id).execute()
                _ = try? await client.storage.from(Self.bucket).remove(paths: [path])
                throw error
            }
        }

        // See InstantsChangeSignal — lets already-visited tabs (Profile,
        // Friends' Instants feed) notice a new instant exists instead of
        // showing stale data until the app is relaunched.
        await InstantsChangeSignal.shared.bump()

        // Anchored at post time, not recomputed later — see
        // InstantExpiryReminderScheduler's doc comment. A second post
        // within the visibility window naturally replaces this.
        await InstantExpiryReminderScheduler.requestAuthorizationIfNeeded()
        await InstantExpiryReminderScheduler.reschedule(postedAt: inserted.createdAt, instantID: inserted.id)

        return inserted
    }

    private func insertInstant(_ payload: NewInstantPayload) async throws -> Instant {
        try await client
            .from("instants")
            .insert(payload)
            .select()
            .single()
            .execute()
            .value
    }

    /// One instant by id (RLS decides whether it's visible) — the inbox
    /// uses it to open the activity sheet for a reaction/reply.
    public func fetchInstant(id: UUID) async throws -> Instant? {
        let rows: [Instant] = try await client
            .from("instants")
            .select()
            .eq("id", value: id)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    /// The signed-in user's own instants, newest first — the Profile
    /// screen's history list.
    public func fetchMyInstants() async throws -> [Instant] {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        return try await client
            .from("instants")
            .select()
            .eq("user_id", value: me)
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    /// Deletes one of the signed-in user's own instants. The row goes
    /// first (it's what controls visibility); the Storage object removal
    /// is best-effort cleanup.
    public func deleteInstant(_ instant: Instant) async throws {
        _ = try await client.from("instants").delete().eq("id", value: instant.id).execute()
        _ = try? await client.storage.from(Self.bucket).remove(paths: [instant.storagePath])
        InstantExpiryReminderScheduler.cancel(ifFor: instant.id)
        await InstantsChangeSignal.shared.bump()
    }

    /// A short-lived signed URL for displaying one instant's photo
    /// on-demand (the Profile history list, say) — not cached to the App
    /// Group the way the widget's photos are, since this isn't data the
    /// widget needs.
    public func signedURL(for instant: Instant, expiresInSeconds: Int = 300) async throws -> URL {
        try await client.storage
            .from(Self.bucket)
            .createSignedURL(path: instant.storagePath, expiresIn: expiresInSeconds)
    }
}
