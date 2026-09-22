// Phase 6 (Push-driven freshness) — not implemented yet, scaffolded now so
// the shape of the pipeline is visible from Phase 1.
//
// Intended flow (see plan's "Update Flow" and CLAUDE.md):
//   1. Called after a new row is inserted into `instants` (via a Postgres
//      webhook/trigger configured once this function is deployed).
//   2. Look up the poster's accepted friends from `friendships`.
//   3. Look up each friend's registered APNs device token (a table not yet
//      created — add a `device_tokens` migration when Phase 6 starts).
//   4. Send a silent (`content-available: 1`) push via APNs to each friend
//      so their app can refresh its App Group cache and call
//      `WidgetCenter.reloadAllTimelines()`.
//
// Requires an APNs Auth Key (.p8) — see plan's "Deployment" step 3 — stored
// as a Supabase Edge Function secret, never committed here.

Deno.serve(async (_req) => {
  return new Response(
    JSON.stringify({ status: "not_implemented", phase: 6 }),
    { headers: { "Content-Type": "application/json" }, status: 501 }
  );
});
