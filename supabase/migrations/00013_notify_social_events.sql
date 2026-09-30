-- Extends the Phase 6 push pipeline (see 00005_notify_friends_webhook.sql)
-- to two more events, both hitting the SAME already-deployed
-- notify-friends function — it now dispatches on `table`/`status` inside
-- the function body (see that file's comment) rather than needing a
-- second deployed function or a second set of APNs secrets:
--
--   1. A friend request arriving (`friendships` INSERT, status='pending')
--      — notifies the addressee.
--   2. A friend request being accepted (`friendships` UPDATE, status
--      becomes 'accepted') — notifies the original requester.
--
-- Requested 2026-09-28 alongside the "friend posted an Instant" visible
-- alert added to the existing instants trigger's payload in the same
-- session — see that day's changelog entry.

create or replace function public.notify_friend_request_webhook()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    perform net.http_post(
        url := 'https://zhtwnwshwnbvawztmyja.supabase.co/functions/v1/notify-friends',
        body := jsonb_build_object('type', 'INSERT', 'table', 'friendships', 'record', to_jsonb(new)),
        headers := jsonb_build_object('Content-Type', 'application/json')
    );
    return new;
end;
$$;

drop trigger if exists "friendships_notify_request" on public.friendships;
create trigger "friendships_notify_request"
after insert on public.friendships
for each row
when (new.status = 'pending')
execute function public.notify_friend_request_webhook();

create or replace function public.notify_friend_accepted_webhook()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    perform net.http_post(
        url := 'https://zhtwnwshwnbvawztmyja.supabase.co/functions/v1/notify-friends',
        body := jsonb_build_object('type', 'UPDATE', 'table', 'friendships', 'record', to_jsonb(new)),
        headers := jsonb_build_object('Content-Type', 'application/json')
    );
    return new;
end;
$$;

-- `is distinct from` (not `!=`) so a NULL old status can't suppress the
-- trigger — not expected given the schema's not-null status column, but
-- cheap insurance against the classic NULL-comparison footgun.
drop trigger if exists "friendships_notify_accepted" on public.friendships;
create trigger "friendships_notify_accepted"
after update on public.friendships
for each row
when (new.status = 'accepted' and old.status is distinct from 'accepted')
execute function public.notify_friend_accepted_webhook();
