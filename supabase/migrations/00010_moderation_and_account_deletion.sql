-- App Store readiness (Guidelines 1.2 UGC + 5.1.1(v)): user blocking,
-- content/user reports, and in-app account deletion.

-- ---------------------------------------------------------------------
-- blocks
-- ---------------------------------------------------------------------
create table public.blocks (
    blocker_id uuid not null references public.profiles (id) on delete cascade,
    blocked_id uuid not null references public.profiles (id) on delete cascade,
    created_at timestamptz not null default now(),
    primary key (blocker_id, blocked_id),
    constraint blocks_not_self check (blocker_id <> blocked_id)
);

alter table public.blocks enable row level security;

create policy "users can read their own blocks"
    on public.blocks for select to authenticated
    using (auth.uid() = blocker_id);

create policy "users can block others"
    on public.blocks for insert to authenticated
    with check (auth.uid() = blocker_id);

create policy "users can unblock"
    on public.blocks for delete to authenticated
    using (auth.uid() = blocker_id);

-- security definer so a friend request's RLS check can see blocks in
-- *either* direction without letting the requester read the blocker's
-- `blocks` rows (the select policy above only exposes your own).
create or replace function public.is_blocked_between(a uuid, b uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
    select exists (
        select 1 from public.blocks
        where (blocker_id = a and blocked_id = b)
           or (blocker_id = b and blocked_id = a)
    );
$$;

revoke all on function public.is_blocked_between(uuid, uuid) from public, anon;
grant execute on function public.is_blocked_between(uuid, uuid) to authenticated;

drop policy "users can send a friend request as themselves" on public.friendships;
create policy "users can send a friend request as themselves"
    on public.friendships for insert to authenticated
    with check (
        auth.uid() = requester_id
        and not public.is_blocked_between(requester_id, addressee_id)
    );

-- ---------------------------------------------------------------------
-- reports — write-only from the client; review them in the dashboard.
-- ---------------------------------------------------------------------
create table public.reports (
    id uuid primary key default gen_random_uuid(),
    reporter_id uuid not null references public.profiles (id) on delete cascade,
    reported_user_id uuid not null references public.profiles (id) on delete cascade,
    instant_id uuid references public.instants (id) on delete set null,
    reason text not null check (reason in ('spam', 'inappropriate', 'harassment', 'other')),
    created_at timestamptz not null default now()
);

alter table public.reports enable row level security;

create policy "users can file reports as themselves"
    on public.reports for insert to authenticated
    with check (auth.uid() = reporter_id and reporter_id <> reported_user_id);

-- ---------------------------------------------------------------------
-- Account deletion. Deleting the auth user cascades through profiles to
-- instants, groups, memberships, friendships, device tokens, blocks and
-- reports. The client removes the user's Storage objects first (the
-- Storage API is the only thing that deletes the actual files).
-- ---------------------------------------------------------------------
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = public, auth
as $$
begin
    if auth.uid() is null then
        raise exception 'not authenticated';
    end if;
    delete from auth.users where id = auth.uid();
end;
$$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
