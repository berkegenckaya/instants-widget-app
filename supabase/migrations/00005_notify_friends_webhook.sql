-- Wires supabase/functions/notify-friends to fire automatically on every
-- new instant.
--
-- Originally written against `supabase_functions.http_request` (what the
-- Dashboard's "Database Webhooks" UI sets up) — that schema doesn't exist
-- on this project (a provisioning difference between Supabase project
-- generations), so this uses `pg_net` directly instead: the lower-level
-- extension `supabase_functions.http_request` itself is built on, and
-- available on every Supabase project regardless of that difference.
--
-- The project ref in the URL is not a secret (same public identifier
-- that's in Config/Secrets.xcconfig's SUPABASE_URL) — the function itself
-- gates on real secrets (APNs credentials) before doing anything.
--
-- Requires the Edge Function to be deployed with JWT verification off
-- (`supabase functions deploy notify-friends --no-verify-jwt`), since
-- this call comes from Postgres itself, not a signed-in user — see
-- CLAUDE.md Phase 6 changelog for the deploy step.

create extension if not exists pg_net with schema extensions;

create or replace function public.notify_friends_webhook()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    perform net.http_post(
        url := 'https://zhtwnwshwnbvawztmyja.supabase.co/functions/v1/notify-friends',
        body := jsonb_build_object('type', 'INSERT', 'table', 'instants', 'record', to_jsonb(new)),
        headers := jsonb_build_object('Content-Type', 'application/json')
    );
    return new;
end;
$$;

create trigger "instants_notify_friends"
after insert on public.instants
for each row
execute function public.notify_friends_webhook();
