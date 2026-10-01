// Phase 6 — push fan-out, extended 2026-09-28 to cover several event
// types instead of just one. Triggered by several separate Database
// Webhooks / scheduled cron functions (`pg_net`, see
// supabase/migrations/00005_notify_friends_webhook.sql, 00013_notify_
// social_events.sql, 00014_notify_reactions.sql, 00015_group_streak_
// risk.sql, 00016_group_streak_broken_and_milestone.sql), all POSTing
// to this same function with a `{ type, table, record }` envelope — the
// dispatch below branches on `table` (and, for `friendships`, on
// `record.status`) rather than needing several separate deployed
// functions/secrets sets:
//
//   1. INSERT on `instants` — the original Phase 6 behavior: tells every
//      accepted friend to refresh their widget, PLUS (new) shows them a
//      real "<name> posted an Instant" banner. Combining `alert` and
//      `content-available: 1` in one push is Apple's documented pattern
//      for "show something AND silently refresh" — no second push needed.
//   2. INSERT on `friendships` where status = 'pending' — notifies the
//      addressee they got a friend request.
//   3. UPDATE on `friendships` where status becomes 'accepted' — notifies
//      the original requester their request was accepted.
//   4. INSERT on `instant_reactions` — notifies the instant's poster
//      someone reacted (INSERT-only, see 00014's comment).
//   5. A daily cron scan (`group_streak_risk`) — notifies a whole group
//      that its streak is at risk because someone hasn't posted yet today.
//   7. (2026-09-30) Statement-level INSERT on `instant_shares` — replaces
//      #1 as the "new instant" trigger (see migration 00021): record is
//      `{ instant_id, group_ids }`, and only members of those groups are
//      notified. #1 used to reach every accepted friend, caption included,
//      regardless of which groups the instant was shared to.
//   8. (2026-09-30) INSERT on `instant_replies` — tells the poster someone
//      replied, with the reply text.
//   6. `evaluate_group_streaks()`'s daily cron detecting a streak that
//      broke (`group_streak_broken`) or crossed a milestone
//      (`group_streak_milestone`) — notifies the whole group either way.
//
// Requires three secrets, set via `supabase secrets set` (not committed
// here — see CLAUDE.md "Deployment"):
//   APNS_KEY_ID    — the .p8 Auth Key's Key ID, from App Store Connect
//   APNS_TEAM_ID   — the Apple Developer team ID
//   APNS_AUTH_KEY  — the .p8 file's contents (PEM), as a single string
// Until those exist, this function detects it's unconfigured and no-ops
// with a 200 — see CLAUDE.md's Phase 6 changelog entry (this safety net
// predates the paid account existing and is kept regardless).
//
// Deploy with JWT verification off — every caller is Postgres (pg_net)
// on a row change, not a signed-in user. Since 2026-10-01 (migration
// 00022) every caller instead sends a shared secret in `x-webhook-secret`,
// checked by `isAuthorizedCaller` — without it this endpoint was open to
// anyone and trusted the payload (fake friend-request / reply pushes).
//   supabase functions deploy notify-friends --no-verify-jwt

import { createClient } from "npm:@supabase/supabase-js@2";

const APNS_TOPIC = "com.berkegenckaya.instants";

Deno.serve(async (req) => {
  const keyId = Deno.env.get("APNS_KEY_ID");
  const teamId = Deno.env.get("APNS_TEAM_ID");
  const authKeyPem = Deno.env.get("APNS_AUTH_KEY");

  if (!keyId || !teamId || !authKeyPem) {
    return json({ status: "not_configured", message: "APNs secrets not set yet — see CLAUDE.md Apple Developer Account Timing" }, 200);
  }

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    // Service role — this function runs server-side and intentionally
    // needs to read across users (friends' tokens, other users'
    // profiles), which RLS would otherwise block. Never exposed to any
    // client.
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
  );

  if (!(await isAuthorizedCaller(supabase, req.headers.get("x-webhook-secret")))) {
    return json({ status: "unauthorized" }, 401);
  }

  const payload = await req.json().catch(() => null);
  const table: string | undefined = payload?.table;
  const record = payload?.record;
  if (!table || !record) {
    return json({ status: "ignored", message: "No table/record in webhook payload" }, 200);
  }

  const jwt = await buildApnsJwt({ keyId, teamId, authKeyPem });

  if (table === "instant_shares") {
    return await handleNewInstantShares({ supabase, jwt, instantId: record.instant_id, groupIds: record.group_ids ?? [] });
  }
  if (table === "instant_replies") {
    return await handleReply({ supabase, jwt, reply: record });
  }
  if (table === "reports") {
    return await handleReport({ supabase, jwt, report: record });
  }
  if (table === "instants") {
    // Pre-00021 trigger. Kept only so a database that hasn't applied
    // 00021 yet still gets pushes; 00021 drops that trigger.
    return await handleNewInstant({ supabase, jwt, instant: record });
  }
  if (table === "friendships") {
    if (record.status === "pending") {
      return await handleFriendRequest({ supabase, jwt, friendship: record });
    }
    if (record.status === "accepted") {
      return await handleFriendAccepted({ supabase, jwt, friendship: record });
    }
  }
  if (table === "instant_reactions") {
    return await handleReaction({ supabase, jwt, reaction: record });
  }
  if (table === "group_streak_risk") {
    return await handleStreakRisk({ supabase, jwt, groupId: record.group_id });
  }
  if (table === "group_streak_broken") {
    return await handleStreakBroken({ supabase, jwt, groupId: record.group_id, oldStreak: record.old_streak });
  }
  if (table === "group_streak_milestone") {
    return await handleStreakMilestone({ supabase, jwt, groupId: record.group_id, streak: record.streak, milestone: record.milestone });
  }
  return json({ status: "ignored", message: `Unhandled table/status: ${table}/${record.status}` }, 200);
});

/// Original Phase 6 behavior, plus a visible "<name> posted an Instant"
/// banner alongside the silent widget-refresh push.
async function handleNewInstant(args: { supabase: ReturnType<typeof createClient>; jwt: string; instant: any }): Promise<Response> {
  const { supabase, jwt, instant } = args;
  const posterId: string | undefined = instant.user_id;
  if (!posterId) {
    return json({ status: "ignored", message: "No instants row in webhook payload" }, 200);
  }

  const { data: friendships, error: friendshipsError } = await supabase
    .from("friendships")
    .select("requester_id, addressee_id")
    .eq("status", "accepted")
    .or(`requester_id.eq.${posterId},addressee_id.eq.${posterId}`);

  if (friendshipsError) return json({ status: "error", message: friendshipsError.message }, 500);

  const friendIds = (friendships ?? []).map((f) =>
    f.requester_id === posterId ? f.addressee_id : f.requester_id
  );
  if (friendIds.length === 0) {
    return json({ status: "ok", sent: 0, reason: "poster has no accepted friends" }, 200);
  }

  const [{ data: tokens, error: tokensError }, posterProfile] = await Promise.all([
    supabase.from("device_tokens").select("token, environment").in("user_id", friendIds),
    fetchProfileName(supabase, posterId),
  ]);
  if (tokensError) return json({ status: "error", message: tokensError.message }, 500);

  const alert = {
    title: `${posterProfile} posted an Instant`,
    body: typeof instant.caption === "string" && instant.caption.length > 0 ? instant.caption : "Tap to see it",
  };
  const data = { type: "new_instant", posterId, instantId: instant.id };

  const results = await Promise.allSettled(
    (tokens ?? []).map((t) =>
      sendPush({ token: t.token, environment: t.environment, jwt, alert, contentAvailable: true, data })
    )
  );
  const sent = results.filter((r) => r.status === "fulfilled").length;
  return json({ status: "ok", sent, attempted: results.length }, 200);
}

/// "<name> posted an Instant", sent only to members of the groups the
/// instant was shared to (never the poster). Same combined alert +
/// content-available push as `handleNewInstant`, so widgets refresh too.
async function handleNewInstantShares(args: { supabase: ReturnType<typeof createClient>; jwt: string; instantId: string; groupIds: string[] }): Promise<Response> {
  const { supabase, jwt, instantId, groupIds } = args;
  if (!instantId || groupIds.length === 0) {
    return json({ status: "ignored", message: "No instant_id/group_ids" }, 200);
  }

  const [{ data: instant, error: instantError }, { data: members, error: membersError }] = await Promise.all([
    supabase.from("instants").select("id, user_id, caption").eq("id", instantId).maybeSingle(),
    supabase.from("group_members").select("friend_id").in("group_id", groupIds),
  ]);
  if (instantError) return json({ status: "error", message: instantError.message }, 500);
  if (membersError) return json({ status: "error", message: membersError.message }, 500);
  if (!instant) return json({ status: "ignored", message: "Instant not found (deleted?)" }, 200);

  const recipientIds = [...new Set((members ?? []).map((m) => m.friend_id))].filter((id) => id !== instant.user_id);
  if (recipientIds.length === 0) {
    return json({ status: "ok", sent: 0, reason: "no one in the shared groups" }, 200);
  }

  const [{ data: tokens, error: tokensError }, posterName] = await Promise.all([
    supabase.from("device_tokens").select("token, environment").in("user_id", recipientIds),
    fetchProfileName(supabase, instant.user_id),
  ]);
  if (tokensError) return json({ status: "error", message: tokensError.message }, 500);

  const alert = {
    title: `${posterName} posted an Instant`,
    body: typeof instant.caption === "string" && instant.caption.length > 0 ? instant.caption : "Tap to see it",
  };
  const data = { type: "new_instant", posterId: instant.user_id, instantId };

  const results = await Promise.allSettled(
    (tokens ?? []).map((t) =>
      sendPush({ token: t.token, environment: t.environment, jwt, alert, contentAvailable: true, data })
    )
  );
  const sent = results.filter((r) => r.status === "fulfilled").length;
  return json({ status: "ok", sent, attempted: results.length }, 200);
}

/// Tells the moderator (migration 00024's `moderator_user_id`) a report
/// was filed, so it can be reviewed within the Terms' 24 hours.
// deno-lint-ignore no-explicit-any
async function handleReport(args: { supabase: ReturnType<typeof createClient>; jwt: string; report: any }): Promise<Response> {
  const { supabase, jwt, report } = args;
  const moderatorId: string | undefined = report.moderator_id;
  if (!moderatorId) return json({ status: "ignored", message: "No moderator configured" }, 200);

  const [{ data: tokens, error: tokensError }, reportedName] = await Promise.all([
    supabase.from("device_tokens").select("token, environment").eq("user_id", moderatorId),
    fetchProfileName(supabase, report.reported_user_id),
  ]);
  if (tokensError) return json({ status: "error", message: tokensError.message }, 500);

  const alert = {
    title: "New report to review",
    body: `${reportedName} was reported (${report.reason}). Review it in Supabase → reports.`,
  };
  const results = await Promise.allSettled(
    (tokens ?? []).map((t) => sendPush({ token: t.token, environment: t.environment, jwt, alert, data: { type: "report" } }))
  );
  const sent = results.filter((r) => r.status === "fulfilled").length;
  return json({ status: "ok", sent, attempted: results.length }, 200);
}

/// "<name> replied: <text>" to the instant's poster.
async function handleReply(args: { supabase: ReturnType<typeof createClient>; jwt: string; reply: any }): Promise<Response> {
  const { supabase, jwt, reply } = args;
  const instantId: string | undefined = reply.instant_id;
  const senderId: string | undefined = reply.sender_id;
  if (!instantId || !senderId) {
    return json({ status: "ignored", message: "Reply row missing instant_id/sender_id" }, 200);
  }

  const { data: instant, error: instantError } = await supabase
    .from("instants").select("user_id").eq("id", instantId).maybeSingle();
  if (instantError) return json({ status: "error", message: instantError.message }, 500);
  const posterId: string | undefined = instant?.user_id;
  if (!posterId || posterId === senderId) {
    return json({ status: "ok", sent: 0, reason: "no poster or self-reply" }, 200);
  }

  const [{ data: tokens, error: tokensError }, senderName] = await Promise.all([
    supabase.from("device_tokens").select("token, environment").eq("user_id", posterId),
    fetchProfileName(supabase, senderId),
  ]);
  if (tokensError) return json({ status: "error", message: tokensError.message }, 500);

  const text = [reply.emoji, reply.body].filter((part) => typeof part === "string" && part.length > 0).join(" ");
  const alert = { title: `${senderName} replied`, body: text || "Tap to read it" };
  const data = { type: "reply", instantId, senderId };

  const results = await Promise.allSettled(
    (tokens ?? []).map((t) => sendPush({ token: t.token, environment: t.environment, jwt, alert, data }))
  );
  const sent = results.filter((r) => r.status === "fulfilled").length;
  return json({ status: "ok", sent, attempted: results.length }, 200);
}

/// New: tells the addressee "<requester> sent you a friend request."
async function handleFriendRequest(args: { supabase: ReturnType<typeof createClient>; jwt: string; friendship: any }): Promise<Response> {
  const { supabase, jwt, friendship } = args;
  const addresseeId: string | undefined = friendship.addressee_id;
  const requesterId: string | undefined = friendship.requester_id;
  if (!addresseeId || !requesterId) {
    return json({ status: "ignored", message: "Friendship row missing requester/addressee" }, 200);
  }

  const [{ data: tokens, error: tokensError }, requesterName] = await Promise.all([
    supabase.from("device_tokens").select("token, environment").eq("user_id", addresseeId),
    fetchProfileName(supabase, requesterId),
  ]);
  if (tokensError) return json({ status: "error", message: tokensError.message }, 500);

  const alert = { title: "New friend request", body: `${requesterName} wants to be friends on Instants` };
  const data = { type: "friend_request", friendshipId: friendship.id, requesterId };

  const results = await Promise.allSettled(
    (tokens ?? []).map((t) => sendPush({ token: t.token, environment: t.environment, jwt, alert, data }))
  );
  const sent = results.filter((r) => r.status === "fulfilled").length;
  return json({ status: "ok", sent, attempted: results.length }, 200);
}

/// New: tells the original requester "<addressee> accepted your friend request."
async function handleFriendAccepted(args: { supabase: ReturnType<typeof createClient>; jwt: string; friendship: any }): Promise<Response> {
  const { supabase, jwt, friendship } = args;
  const addresseeId: string | undefined = friendship.addressee_id;
  const requesterId: string | undefined = friendship.requester_id;
  if (!addresseeId || !requesterId) {
    return json({ status: "ignored", message: "Friendship row missing requester/addressee" }, 200);
  }

  const [{ data: tokens, error: tokensError }, addresseeName] = await Promise.all([
    supabase.from("device_tokens").select("token, environment").eq("user_id", requesterId),
    fetchProfileName(supabase, addresseeId),
  ]);
  if (tokensError) return json({ status: "error", message: tokensError.message }, 500);

  const alert = { title: "Friend request accepted", body: `${addresseeName} accepted your friend request` };
  const data = { type: "friend_accepted", otherUserId: addresseeId };

  const results = await Promise.allSettled(
    (tokens ?? []).map((t) => sendPush({ token: t.token, environment: t.environment, jwt, alert, data }))
  );
  const sent = results.filter((r) => r.status === "fulfilled").length;
  return json({ status: "ok", sent, attempted: results.length }, 200);
}

/// New: tells the instant's poster "<reactor> reacted <emoji> to your
/// Instant." INSERT-only trigger (see 00014) — a changed reaction goes
/// through UPDATE and isn't wired, deliberately, to avoid re-notifying
/// the poster every time a reactor swaps their emoji.
async function handleReaction(args: { supabase: ReturnType<typeof createClient>; jwt: string; reaction: any }): Promise<Response> {
  const { supabase, jwt, reaction } = args;
  const instantId: string | undefined = reaction.instant_id;
  const reactorId: string | undefined = reaction.user_id;
  const emoji: string = typeof reaction.emoji === "string" ? reaction.emoji : "👍";
  if (!instantId || !reactorId) {
    return json({ status: "ignored", message: "Reaction row missing instant_id/user_id" }, 200);
  }

  const { data: instant, error: instantError } = await supabase
    .from("instants")
    .select("user_id")
    .eq("id", instantId)
    .maybeSingle();
  if (instantError) return json({ status: "error", message: instantError.message }, 500);
  const posterId: string | undefined = instant?.user_id;
  if (!posterId) {
    return json({ status: "ignored", message: "Reacted-to instant not found" }, 200);
  }
  // Defensive — RLS doesn't currently forbid reacting to your own
  // instant, though the UI never offers it. Skip rather than push
  // someone a notification about their own reaction.
  if (reactorId === posterId) {
    return json({ status: "ok", sent: 0, reason: "self-reaction" }, 200);
  }

  const [{ data: tokens, error: tokensError }, reactorName] = await Promise.all([
    supabase.from("device_tokens").select("token, environment").eq("user_id", posterId),
    fetchProfileName(supabase, reactorId),
  ]);
  if (tokensError) return json({ status: "error", message: tokensError.message }, 500);

  const alert = { title: "New reaction", body: `${reactorName} reacted ${emoji} to your Instant` };
  const data = { type: "reaction", instantId, reactorId };

  const results = await Promise.allSettled(
    (tokens ?? []).map((t) => sendPush({ token: t.token, environment: t.environment, jwt, alert, data }))
  );
  const sent = results.filter((r) => r.status === "fulfilled").length;
  return json({ status: "ok", sent, attempted: results.length }, 200);
}

/// New: tells every member of a group (owner included) that its streak
/// is at risk today because someone hasn't posted yet — fired by a daily
/// cron scan (see 00015), not a row trigger.
async function handleStreakRisk(args: { supabase: ReturnType<typeof createClient>; jwt: string; groupId: string }): Promise<Response> {
  const { supabase, jwt, groupId } = args;
  const { userIDs, groupName } = await fetchGroupMemberUserIDs(supabase, groupId);
  if (userIDs.length === 0) {
    return json({ status: "ignored", message: "Group has no members to notify" }, 200);
  }

  const { data: tokens, error: tokensError } = await supabase
    .from("device_tokens")
    .select("token, environment")
    .in("user_id", userIDs);
  if (tokensError) return json({ status: "error", message: tokensError.message }, 500);

  const alert = { title: "Streak at risk", body: `🔥 ${groupName}'s streak is at risk — someone hasn't posted today` };
  const data = { type: "streak_risk", groupId };

  const results = await Promise.allSettled(
    (tokens ?? []).map((t) => sendPush({ token: t.token, environment: t.environment, jwt, alert, data }))
  );
  const sent = results.filter((r) => r.status === "fulfilled").length;
  return json({ status: "ok", sent, attempted: results.length }, 200);
}

/// New: tells every member of a group its streak just ended — fired by
/// `evaluate_group_streaks()`'s daily cron when it detects
/// old_streak > 0 and new_streak = 0 (see 00016).
async function handleStreakBroken(args: { supabase: ReturnType<typeof createClient>; jwt: string; groupId: string; oldStreak: number }): Promise<Response> {
  const { supabase, jwt, groupId } = args;
  const { userIDs, groupName } = await fetchGroupMemberUserIDs(supabase, groupId);
  if (userIDs.length === 0) {
    return json({ status: "ignored", message: "Group has no members to notify" }, 200);
  }

  const { data: tokens, error: tokensError } = await supabase
    .from("device_tokens")
    .select("token, environment")
    .in("user_id", userIDs);
  if (tokensError) return json({ status: "error", message: tokensError.message }, 500);

  const alert = { title: "Streak ended", body: `💔 ${groupName}'s streak ended — start a new one today` };
  const data = { type: "streak_broken", groupId };

  const results = await Promise.allSettled(
    (tokens ?? []).map((t) => sendPush({ token: t.token, environment: t.environment, jwt, alert, data }))
  );
  const sent = results.filter((r) => r.status === "fulfilled").length;
  return json({ status: "ok", sent, attempted: results.length }, 200);
}

/// New: tells every member of a group it just crossed a streak
/// milestone (7/30/100 days) — fired by the same cron as
/// `handleStreakBroken` (see 00016).
async function handleStreakMilestone(args: { supabase: ReturnType<typeof createClient>; jwt: string; groupId: string; streak: number; milestone: number }): Promise<Response> {
  const { supabase, jwt, groupId, milestone } = args;
  const { userIDs, groupName } = await fetchGroupMemberUserIDs(supabase, groupId);
  if (userIDs.length === 0) {
    return json({ status: "ignored", message: "Group has no members to notify" }, 200);
  }

  const { data: tokens, error: tokensError } = await supabase
    .from("device_tokens")
    .select("token, environment")
    .in("user_id", userIDs);
  if (tokensError) return json({ status: "error", message: tokensError.message }, 500);

  const alert = { title: "Streak milestone!", body: `🎉 ${groupName} hit a ${milestone}-day streak!` };
  const data = { type: "streak_milestone", groupId, milestone };

  const results = await Promise.allSettled(
    (tokens ?? []).map((t) => sendPush({ token: t.token, environment: t.environment, jwt, alert, data }))
  );
  const sent = results.filter((r) => r.status === "fulfilled").length;
  return json({ status: "ok", sent, attempted: results.length }, 200);
}

/// Shared by the three group-streak handlers above: a group's owner +
/// every member, deduplicated, plus the group's name for the alert body.
async function fetchGroupMemberUserIDs(supabase: ReturnType<typeof createClient>, groupId: string): Promise<{ userIDs: string[]; groupName: string }> {
  const [{ data: group }, { data: members }] = await Promise.all([
    supabase.from("groups").select("owner_id, name").eq("id", groupId).maybeSingle(),
    supabase.from("group_members").select("friend_id").eq("group_id", groupId),
  ]);
  const ids = new Set<string>((members ?? []).map((m) => m.friend_id));
  if (group?.owner_id) ids.add(group.owner_id);
  return { userIDs: [...ids], groupName: group?.name ?? "Your group" };
}

/// `display_name` when set, falling back to `username` — same
/// precedence every other screen in the app uses for showing a person's
/// name. Falls back to a generic label rather than throwing if the
/// profile lookup itself fails; a notification firing with a slightly
/// worse name beats a notification not firing at all.
async function fetchProfileName(supabase: ReturnType<typeof createClient>, userId: string): Promise<string> {
  const { data } = await supabase.from("profiles").select("username, display_name").eq("id", userId).maybeSingle();
  return data?.display_name || data?.username || "Someone";
}

/// The expected secret, read once per function instance through the
/// service-role-only `notify_webhook_secret()` RPC (migration 00022).
let cachedWebhookSecret: string | null | undefined;

/// True when the request carries the database's shared secret. If 00022
/// isn't applied yet (the RPC doesn't exist) requests are still allowed,
/// so deploying this before the migration can't stop pushes; once the
/// migration exists, the check is enforced.
async function isAuthorizedCaller(supabase: ReturnType<typeof createClient>, provided: string | null): Promise<boolean> {
  if (cachedWebhookSecret === undefined) {
    const { data, error } = await supabase.rpc("notify_webhook_secret");
    if (error) {
      const missing = error.code === "PGRST202" || /could not find the function/i.test(error.message);
      if (missing) return true;
      return false;
    }
    cachedWebhookSecret = typeof data === "string" && data.length > 0 ? data : null;
  }
  if (!cachedWebhookSecret || !provided) return false;
  return timingSafeEqual(provided, cachedWebhookSecret);
}

function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function json(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

/// Sends one APNs push. With `alert` present this is a normal, visible
/// notification (`apns-push-type: alert`, high priority) — optionally
/// also carrying `content-available: 1` so `AppDelegate`'s background
/// handler still runs alongside showing the banner (Apple's documented
/// pattern for "visible AND silently refresh", used by `new_instant`).
/// Without `alert` (not used today, kept for any future silent-only
/// case) it falls back to the original background-only push.
async function sendPush(args: {
  token: string;
  environment: string;
  jwt: string;
  alert?: { title: string; body: string };
  contentAvailable?: boolean;
  data?: Record<string, unknown>;
}): Promise<void> {
  const host = args.environment === "production"
    ? "https://api.push.apple.com"
    : "https://api.sandbox.push.apple.com";

  const aps: Record<string, unknown> = {};
  if (args.alert) {
    aps.alert = args.alert;
    aps.sound = "default";
  }
  if (args.contentAvailable) {
    aps["content-available"] = 1;
  }

  const response = await fetch(`${host}/3/device/${args.token}`, {
    method: "POST",
    headers: {
      "authorization": `bearer ${args.jwt}`,
      "apns-topic": APNS_TOPIC,
      "apns-push-type": args.alert ? "alert" : "background",
      "apns-priority": args.alert ? "10" : "5",
      "content-type": "application/json",
    },
    body: JSON.stringify({ aps, ...(args.data ?? {}) }),
  });

  if (!response.ok) {
    throw new Error(`APNs rejected push: ${response.status} ${await response.text()}`);
  }
}

/// Builds the ES256-signed JWT APNs' token-based auth requires. Hand-
/// rolled via Web Crypto (available natively in Deno) rather than a
/// dependency — this is the entire JWT, no external package needed.
async function buildApnsJwt(args: { keyId: string; teamId: string; authKeyPem: string }): Promise<string> {
  const header = base64url(JSON.stringify({ alg: "ES256", kid: args.keyId }));
  const claims = base64url(JSON.stringify({ iss: args.teamId, iat: Math.floor(Date.now() / 1000) }));
  const signingInput = `${header}.${claims}`;

  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToDer(args.authKeyPem),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"]
  );
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    new TextEncoder().encode(signingInput)
  );

  return `${signingInput}.${base64url(new Uint8Array(signature))}`;
}

function base64url(input: string | Uint8Array): string {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : input;
  return btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
}

function pemToDer(pem: string): ArrayBuffer {
  const base64 = pem
    .replace(/-----BEGIN PRIVATE KEY-----/, "")
    .replace(/-----END PRIVATE KEY-----/, "")
    .replace(/\s+/g, "");
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}
