-- SECURITY (2026-10-01): authenticate calls to the notify-friends Edge
-- Function.
--
-- notify-friends is deployed with --no-verify-jwt (its callers are
-- Postgres triggers/cron via pg_net, not signed-in users) and it trusted
-- whatever payload it was sent. Anyone on the internet could POST to it:
-- e.g. a fake `friendships` record to push "X sent you a friend request"
-- to any user id, or a fake `instant_replies` record to push arbitrary
-- text to an instant's poster. Confirmed live before this fix.
--
-- Fix: a random shared secret, generated here and never leaving the
-- database except to the function:
--   * every trigger/cron function that calls notify-friends now sends it
--     in an `x-webhook-secret` header (via `notify_webhook_headers()`);
--   * the function fetches the expected value through
--     `notify_webhook_secret()` — executable by service_role only — and
--     rejects any request whose header doesn't match.
-- Nothing has to be copied into `supabase secrets` by hand.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists private.app_secrets (
    name text primary key,
    value text not null
);
revoke all on private.app_secrets from public, anon, authenticated;

-- 64 hex chars (~244 random bits) from two v4 UUIDs; no extension needed.
insert into private.app_secrets (name, value)
values ('notify_webhook_secret', replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''))
on conflict (name) do nothing;

create or replace function public.notify_webhook_headers()
returns jsonb
language sql
security definer
stable
set search_path = public
as $$
    select jsonb_build_object(
        'Content-Type', 'application/json',
        'x-webhook-secret', (select value from private.app_secrets where name = 'notify_webhook_secret')
    );
$$;
revoke execute on function public.notify_webhook_headers() from public, anon, authenticated;

create or replace function public.notify_webhook_secret()
returns text
language sql
security definer
stable
set search_path = public
as $$
    select value from private.app_secrets where name = 'notify_webhook_secret';
$$;
revoke execute on function public.notify_webhook_secret() from public, anon, authenticated;
grant execute on function public.notify_webhook_secret() to service_role;

-- Rewrite every function that posts to notify-friends so it sends the
-- secret header. Done from the live definitions (pg_get_functiondef)
-- rather than re-pasting each body, so the long streak functions
-- (00016/00017) aren't duplicated here and can't drift. All of them use
-- the identical header expression replaced below.
do $$
declare
    fn record;
    def text;
begin
    for fn in
        select p.oid
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public'
          and p.prokind = 'f'
          and pg_get_functiondef(p.oid) like '%functions/v1/notify-friends%'
    loop
        def := pg_get_functiondef(fn.oid);
        def := replace(
            def,
            $q$headers := jsonb_build_object('Content-Type', 'application/json')$q$,
            'headers := public.notify_webhook_headers()'
        );
        execute def;
    end loop;

    -- Fail loudly (rolling back this migration) if any caller was missed.
    if exists (
        select 1
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public'
          and p.prokind = 'f'
          and pg_get_functiondef(p.oid) like '%functions/v1/notify-friends%'
          and pg_get_functiondef(p.oid) not like '%notify_webhook_headers()%'
    ) then
        raise exception 'a notify-friends caller was not updated to send the webhook secret';
    end if;
end;
$$;
