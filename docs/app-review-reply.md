# Guideline 2.1 reply — Peek (paste into Resolution Center AND App Review Information → Notes)

**1. Screen recording:** attached (physical iPhone, latest iOS; starts at app launch → Sign in with Apple → username → terms → add friend → post an instant → widget → reply/react → report & block → account deletion).

**2. Purpose and audience**
Peek is a small, private photo-sharing app for close friends (13+). A user takes a photo, chooses which friends or groups can see it, and the photo appears on those friends' Home Screen/Lock Screen widgets, so people stay in touch without opening an app or scrolling a feed. Photos are visible only to friends the poster explicitly shares with; a photo counts as "current" on a friend's widget for 2 hours.

**3. How to access the main features**
- Sign in with Sign in with Apple (the only account type; no password). Use any Apple ID, pick a username.
- Tick the Terms/Privacy checkbox on the sign-in screen.
- To see content, send a friend request to **@peekdemo** (Social tab → Friends → search → Add). It is accepted automatically within seconds, after which three demo friends' photos appear in the Social tab and on the widget.
- Add the widget: long-press Home Screen → "+" → search "Peek".
- Capture tab: take a photo (or pick one), add an optional caption/sticker, choose the audience, tap Send.
- Calendar tab: your own history and group streaks. Profile (top-right avatar): edit profile, blocked users, delete account.
- No in-app purchases, subscriptions or paid features.

**4. External services used**
- Supabase (hosted PostgreSQL, Auth, Storage, Edge Functions) — accounts, friend graph, photos (private bucket, signed URLs), notifications.
- Sign in with Apple (authentication and token revocation on account deletion).
- Apple Push Notification service (friend requests, new photos, replies, streak reminders).
- Apple WidgetKit, Core Location/CLGeocoder (optional place-name caption; only the place name is sent, never coordinates).
- No payment processors, advertising/analytics SDKs, or AI services.

**5. Regional differences:** none; the app works the same in all regions.

**6. Regulated industry / third-party material:** none. All content is created by users.

**Content safety (Guideline 1.2):** users must accept terms with a zero-tolerance policy before signing in; every photo, profile and reply has Report and Block; reports are reviewed within 24 hours and offending users are removed.
**Account deletion (5.1.1(v)):** Profile → Delete account (deletes all data and revokes the Sign in with Apple token).
**Contact:** berkegenckaya@gmail.com
