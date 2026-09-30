import Foundation
import Supabase

public struct InstantViewer: Decodable, Identifiable, Sendable {
    public let viewer: Profile
    public let viewedAt: Date
    public var id: UUID { viewer.id }

    enum CodingKeys: String, CodingKey {
        case viewer
        case viewedAt = "viewed_at"
    }
}

/// "Who saw it": a view is an in-app open or a widget tap-through (iOS
/// can't report a passive widget glance). Widget taps are queued in the
/// App Group and uploaded by `flushPending()`.
public final class InstantViewRepository: Sendable {
    public static let shared = InstantViewRepository()

    private var client: SupabaseClient { SupabaseService.shared.client }

    private init() {}

    private struct Payload: Encodable {
        let instant_id: UUID
        let viewer_id: UUID
    }

    /// Records the view locally (drives the "new" dot) and uploads it.
    /// Call for *other people's* instants only.
    public func recordView(of instantID: UUID) async {
        AppGroupStore.recordViews([instantID])
        await flushPending()
    }

    /// Uploads queued views in one batched upsert — this runs at the
    /// start of every sync, and one request per queued widget tap used to
    /// hold the whole sync up. If the batch is rejected by the server
    /// (e.g. one instant has since been deleted, failing its foreign key
    /// or RLS check), falls back to one row at a time so a single bad row
    /// still can't block the rest. Server rejections are dropped; network
    /// failures are re-queued — same semantics as before.
    public func flushPending() async {
        guard let me = AuthService.shared.currentUserID else { return }
        let pending = AppGroupStore.takePendingViews()
        guard !pending.isEmpty else { return }
        do {
            _ = try await client
                .from("instant_views")
                .upsert(pending.map { Payload(instant_id: $0, viewer_id: me) }, onConflict: "instant_id,viewer_id", ignoreDuplicates: true)
                .execute()
            return
        } catch is PostgrestError {
            // Fall through to per-row uploads below.
        } catch {
            AppGroupStore.requeuePendingViews(pending)
            return
        }
        var retry: [UUID] = []
        for id in pending {
            do {
                _ = try await client
                    .from("instant_views")
                    .upsert(Payload(instant_id: id, viewer_id: me), onConflict: "instant_id,viewer_id", ignoreDuplicates: true)
                    .execute()
            } catch is PostgrestError {
                continue
            } catch {
                retry.append(id)
            }
        }
        AppGroupStore.requeuePendingViews(retry)
    }

    /// Who has seen one of the signed-in user's own instants.
    public func fetchViewers(instantID: UUID) async throws -> [InstantViewer] {
        try await client
            .from("instant_views")
            .select("viewed_at, viewer:profiles!instant_views_viewer_id_fkey(*)")
            .eq("instant_id", value: instantID)
            .order("viewed_at", ascending: false)
            .execute()
            .value
    }

    /// View counts per instant, for the Profile rows.
    public func viewCounts(for instantIDs: [UUID]) async throws -> [UUID: Int] {
        guard !instantIDs.isEmpty else { return [:] }
        struct Row: Decodable { let instant_id: UUID }
        let rows: [Row] = try await client
            .from("instant_views")
            .select("instant_id")
            .in("instant_id", values: instantIDs)
            .execute()
            .value
        return rows.reduce(into: [:]) { $0[$1.instant_id, default: 0] += 1 }
    }
}
