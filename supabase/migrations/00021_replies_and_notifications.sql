-- Replies + in-app notification inbox (2026-09-30), and a privacy fix for
-- the "new instant" push.
--
-- 1. instant_replies — a short private text reply (optionally with an
--    emoji) to someone's instant. Deliberately *private*: only the sender
--    and the poster can read it. Public comments would leak across
--    audiences — an instant shared to two groups would show one group's
--    comments to people in the other who may not know each other.
--
-- 2. notifications — the inbox. One row per recipient per event, written
--    by the security-definer triggers below (clients can't insert), read
--    and marked read by the recipient only. Independent of push: an event
--    lands in the inbox even when the push is never delivered.
--
-- 3. PRIVACY FIX: the "X posted an Instant" push fired on `instants`
--    INSERT and went to *every* accepted friend, with the caption in the
--    banner — even for an instant shared to a single custom group. It
--    couldn't do better: at that moment `instant_shares` rows don't exist
--    yet. It now fires once per post from a statement-level trigger on
--    `instant_shares` (InstantRepository inserts all of a post's shares
--    in one statement), and only members of the shared groups are
--    notified. Requires redeploying notify-friends (handles
--    table = 'instant_shares' and 'instant_replies').

-- 1 ---------------------------------------------------------------------
create table if not exists public.instant_replies (
    id uuid primary key default gen_random_uuid(),
    instant_id uuid not null references public.instants (id) on delete cascade,
    sender_id uuid not null references public.profiles (id) on delete cascade,
    body text not null check (char_length(body) between 1 and 200),
    emoji text check (emoji is null or char_length(emoji) between 1 and 8),
    created_at timestamptz not null default now()
);

create index if not exists instant_replies_instant_idx on public.instant_replies (instant_id, created_at);

alter table public.instant_replies enable row level security;

-- The subquery runs under the sender's own RLS on `instants`, so you can
-- only reply to an instant you can actually see — and never your own.
create policy "users can reply to visible instants"
    on public.instant_replies for insert to authenticated
    with check (
        sender_id = auth.uid()
        and exists (
            select 1 from public.instants i
            where i.id = instant_replies.instant_id and i.user_id <> auth.uid()
        )
    );

create policy "senders and posters can read replies"
    on public.instant_replies for select to authenticated
    using (sender_id = auth.uid() or public.owns_instant(instant_id));

create policy "senders and posters can delete replies"
    on public.instant_replies for delete to authenticated
    using (sender_id = auth.uid() or public.owns_instant(instant_id));

-- 2 ---------------------------------------------------------------------
create table if not exists public.notifications (
    id uuid primary key default gen_random_uuid(),
    recipient_id uuid not null references public.profiles (id) on delete cascade,
    actor_id uuid references public.profiles (id) on delete cascade,
    type text not null check (type in ('new_instant', 'friend_request', 'friend_accepted', 'reaction', 'reply')),
    instant_id uuid references public.instants (id) on delete cascade,
    body text,
    created_at timestamptz not null default now(),
    read_at timestamptz
);

create index if not exists notifications_recipient_idx on public.notifications (recipient_id, created_at desc);
create unique index if not exists notifications_new_instant_once
    on public.notifications (recipient_id, instant_id) where type = 'new_instant';

alter table public.notifications enable row level security;

create policy "recipients read their notifications"
    on public.notifications for select to authenticated
    using (recipient_id = auth.uid());

create policy "recipients mark their notifications read"
    on public.notifications for update to authenticated
    using (recipient_id = auth.uid())
    with check (recipient_id = auth.uid());

create policy "recipients delete their notifications"
    on public.notifications for delete to authenticated
    using (recipient_id = auth.uid());

-- Only `read_at` is client-writable.
revoke update on public.notifications from authenticated;
grant update (read_at) on public.notifications to authenticated;

-- Friend request / accepted ---------------------------------------------
create or replace function public.notify_inbox_friendship()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    if tg_op = 'INSERT' and new.status = 'pending' then
        insert into public.notifications (recipient_id, actor_id, type)
        values (new.addressee_id, new.requester_id, 'friend_request');
    elsif tg_op = 'UPDATE' and new.status = 'accepted' and old.status is distinct from 'accepted' then
        insert into public.notifications (recipient_id, actor_id, type)
        values (new.requester_id, new.addressee_id, 'friend_accepted');
        -- The request itself is handled; mark it read for the addressee.
        update public.notifications
        set read_at = coalesce(read_at, now())
        where recipient_id = new.addressee_id and actor_id = new.requester_id and type = 'friend_request';
    end if;
    return new;
end;
$$;

drop trigger if exists friendships_inbox on public.friendships;
create trigger friendships_inbox
    after insert or update on public.friendships
    for each row execute function public.notify_inbox_friendship();

-- Reaction (first reaction only — same reasoning as 00014) ---------------
create or replace function public.notify_inbox_reaction()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
    poster uuid;
begin
    select user_id into poster from public.instants where id = new.instant_id;
    if poster is not null and poster <> new.user_id then
        insert into public.notifications (recipient_id, actor_id, type, instant_id, body)
        values (poster, new.user_id, 'reaction', new.instant_id, new.emoji);
    end if;
    return new;
end;
$$;

drop trigger if exists instant_reactions_inbox on public.instant_reactions;
create trigger instant_reactions_inbox
    after insert on public.instant_reactions
    for each row execute function public.notify_inbox_reaction();

-- Reply: inbox row + push ------------------------------------------------
create or replace function public.notify_inbox_reply()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
    poster uuid;
begin
    select user_id into poster from public.instants where id = new.instant_id;
    if poster is not null and poster <> new.sender_id then
        insert into public.notifications (recipient_id, actor_id, type, instant_id, body)
        values (poster, new.sender_id, 'reply', new.instant_id,
                trim(coalesce(new.emoji || ' ', '') || new.body));
        perform net.http_post(
            url := 'https://zhtwnwshwnbvawztmyja.supabase.co/functions/v1/notify-friends',
            body := jsonb_build_object('type', 'INSERT', 'table', 'instant_replies', 'record', to_jsonb(new)),
            headers := jsonb_build_object('Content-Type', 'application/json')
        );
    end if;
    return new;
end;
$$;

drop trigger if exists instant_replies_inbox on public.instant_replies;
create trigger instant_replies_inbox
    after insert on public.instant_replies
    for each row execute function public.notify_inbox_reply();

-- 3 — new instant: audience-scoped, once per post ------------------------
drop trigger if exists "instants_notify_friends" on public.instants;

create or replace function public.notify_new_instant_shares()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
    post record;
begin
    for post in
        select s.instant_id, array_agg(distinct s.group_id) as group_ids
        from new_shares s
        group by s.instant_id
    loop
        insert into public.notifications (recipient_id, actor_id, type, instant_id, body)
        select distinct gm.friend_id, i.user_id, 'new_instant', i.id, i.caption
        from public.instants i
        join public.group_members gm on gm.group_id = any (post.group_ids)
        where i.id = post.instant_id and gm.friend_id <> i.user_id
        on conflict (recipient_id, instant_id) where type = 'new_instant' do nothing;

        perform net.http_post(
            url := 'https://zhtwnwshwnbvawztmyja.supabase.co/functions/v1/notify-friends',
            body := jsonb_build_object(
                'type', 'INSERT',
                'table', 'instant_shares',
                'record', jsonb_build_object('instant_id', post.instant_id, 'group_ids', to_jsonb(post.group_ids))
            ),
            headers := jsonb_build_object('Content-Type', 'application/json')
        );
    end loop;
    return null;
end;
$$;

drop trigger if exists instant_shares_notify on public.instant_shares;
create trigger instant_shares_notify
    after insert on public.instant_shares
    referencing new table as new_shares
    for each statement execute function public.notify_new_instant_shares();

-- A declined/cancelled request shouldn't linger in the addressee's inbox.
create or replace function public.clear_inbox_friend_request()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    if old.status = 'pending' then
        delete from public.notifications
        where recipient_id = old.addressee_id and actor_id = old.requester_id and type = 'friend_request';
    end if;
    return old;
end;
$$;

drop trigger if exists friendships_clear_inbox on public.friendships;
create trigger friendships_clear_inbox
    after delete on public.friendships
    for each row execute function public.clear_inbox_friend_request();
