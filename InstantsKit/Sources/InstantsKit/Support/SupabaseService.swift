import Foundation
import Supabase

/// Thin wrapper around the supabase-swift client, shared by the app and the
/// widget extension so both talk to Supabase the same way. Kept deliberately
/// small for now (Phase 1 scaffold) — auth, friend-graph, and instants calls
/// are added feature-by-feature in later phases rather than pre-built here.
public final class SupabaseService: Sendable {
    public static let shared = SupabaseService()

    public let client: SupabaseClient

    private init() {
        client = SupabaseClient(
            supabaseURL: AppConfig.supabaseURL,
            supabaseKey: AppConfig.supabaseAnonKey
        )
    }
}
