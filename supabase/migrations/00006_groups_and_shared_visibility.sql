-- Friend Groups: replaces the flat "any accepted friend sees everything"
-- visibility model with group-scoped sharing. See CLAUDE.md's changelog
-- entry of this date for the full reasoning — short version: the app now
-- has audience control (choose which group(s) receive each posted
-- photo) and group-based widget stacks, both keyed off the same "groups"
-- concept.
--
-- Backward-compat trick: every user gets an auto-provisioned `is_default`
-- "All Friends" group whose membership is kept in sync with accepted
-- friendships in application code (ProfileRepository.claimUsername
-- creates it; FriendshipRepository.respond(accept:) adds both parties to
-- each other's default group). Posting with the default group selected
-- (the app's pre-selected default) behaves exactly like the old
-- "friends see everything" model — nothing breaks for the common case.

-- ---------------------------------------------------------------------
-- groups
-- ---------------------------------------------------------------------
create table public.groups (
    id uuid primary key default gen_random_uuid(),
    owner_id uuid not null references public.profiles (id) on delete cascade,
    name text not null,
    is_default boolean not null default false,
    created_at timestamptz not null default now()
);

alter table public.groups enable row level security;

create policy "users can read their own groups"
    on public.groups for select
    to authenticated
    using (auth.uid() = owner_id);

create policy "users can create their own groups"
    on public.groups for insert
    to authenticated
    with check (auth.uid() = owner_id);

create policy "users can update their own groups"
    on public.groups for update
    to authenticated
    using (auth.uid() = owner_id)
    with check (auth.uid() = owner_id);

create policy "users can delete their own non-default groups"
    on public.groups for delete
    to authenticated
    using (auth.uid() = owner_id and is_default = false);

-- Needed so mutual default-group membership can be set up: when a
-- friend request is accepted, EITHER party can call respond() — that
-- one caller needs to find the *other* person's default group id to
-- add themselves to it (see the group_members self-insert policy
-- below). Scoped to `is_default` only, so a friend's custom groups
-- stay private — only the auto-provisioned default group is
-- discoverable this way.
create policy "friends can read each other's default group"
    on public.groups for select
    to authenticated
    using (
        is_default = true
        and exists (
            select 1 from public.friendships f
            where f.status = 'accepted'
              and (
                  (f.requester_id = auth.uid() and f.addressee_id = owner_id)
                  or (f.addressee_id = auth.uid() and f.requester_id = owner_id)
              )
        )
    );

-- ---------------------------------------------------------------------
-- group_members
-- ---------------------------------------------------------------------
create table public.group_members (
    group_id uuid not null references public.groups (id) on delete cascade,
    friend_id uuid not null references public.profiles (id) on delete cascade,
    added_at timestamptz not null default now(),
    primary key (group_id, friend_id)
);

alter table public.group_members enable row level security;

-- Group owner can see/manage membership of their own groups.
create policy "owners can read their group memberships"
    on public.group_members for select
    to authenticated
    using (
        exists (select 1 from public.groups g where g.id = group_id and g.owner_id = auth.uid())
    );

-- A member can also read rows where *they* are the member — this is what
-- lets the instants RLS policy below resolve correctly when evaluated as
-- the reading (recipient) user, not the group owner.
create policy "members can read their own membership rows"
    on public.group_members for select
    to authenticated
    using (auth.uid() = friend_id);

-- Only the group's owner can add a member, and only an accepted friend.
create policy "owners can add accepted friends to their groups"
    on public.group_members for insert
    to authenticated
    with check (
        exists (select 1 from public.groups g where g.id = group_id and g.owner_id = auth.uid())
        and exists (
            select 1 from public.friendships f
            where f.status = 'accepted'
              and (
                  (f.requester_id = auth.uid() and f.addressee_id = friend_id)
                  or (f.addressee_id = auth.uid() and f.requester_id = friend_id)
              )
        )
    );

create policy "owners can remove members from their groups"
    on public.group_members for delete
    to authenticated
    using (
        exists (select 1 from public.groups g where g.id = group_id and g.owner_id = auth.uid())
    );

-- The self-service half of mutual default-group membership: a user can
-- add *themselves* (never anyone else) to an accepted friend's default
-- group — this is what lets "accept a friend request" make both parties
-- visible to each other's default sharing group without either owning
-- the other's group. See FriendshipRepository.respond(accept:).
create policy "users can add themselves to a friend's default group"
    on public.group_members for insert
    to authenticated
    with check (
        friend_id = auth.uid()
        and exists (
            select 1 from public.groups g
            where g.id = group_id
              and g.is_default = true
              and exists (
                  select 1 from public.friendships f
                  where f.status = 'accepted'
                    and (
                        (f.requester_id = auth.uid() and f.addressee_id = g.owner_id)
                        or (f.addressee_id = auth.uid() and f.requester_id = g.owner_id)
                    )
              )
        )
    );

-- ---------------------------------------------------------------------
-- instant_shares
-- ---------------------------------------------------------------------
create table public.instant_shares (
    instant_id uuid not null references public.instants (id) on delete cascade,
    group_id uuid not null references public.groups (id) on delete cascade,
    primary key (instant_id, group_id)
);

alter table public.instant_shares enable row level security;

-- The poster can see/manage what they shared; a group member can also
-- read the share rows for groups they belong to (needed for the
-- instants policy below to resolve as the reading user).
create policy "posters can read their own instant shares"
    on public.instant_shares for select
    to authenticated
    using (
        exists (select 1 from public.instants i where i.id = instant_id and i.user_id = auth.uid())
    );

create policy "group members can read shares to their groups"
    on public.instant_shares for select
    to authenticated
    using (
        exists (select 1 from public.group_members gm where gm.group_id = instant_shares.group_id and gm.friend_id = auth.uid())
    );

create policy "posters can share their own instants to their own groups"
    on public.instant_shares for insert
    to authenticated
    with check (
        exists (select 1 from public.instants i where i.id = instant_id and i.user_id = auth.uid())
        and exists (select 1 from public.groups g where g.id = group_id and g.owner_id = auth.uid())
    );

-- ---------------------------------------------------------------------
-- instants: replace the flat friendship-based visibility policy
-- ---------------------------------------------------------------------
drop policy "instants are readable by accepted friends" on public.instants;

create policy "instants are readable by shared group members"
    on public.instants for select
    to authenticated
    using (
        auth.uid() = user_id
        or exists (
            select 1
            from public.instant_shares s
            join public.group_members gm on gm.group_id = s.group_id
            where s.instant_id = instants.id
              and gm.friend_id = auth.uid()
        )
    );

-- ---------------------------------------------------------------------
-- storage.objects: same replacement, joined back through instants
-- ---------------------------------------------------------------------
drop policy "accepted friends can read instant photos" on storage.objects;

create policy "shared group members can read instant photos"
    on storage.objects for select
    to authenticated
    using (
        bucket_id = 'instant-photos'
        and (
            (storage.foldername(name))[1] = auth.uid()::text
            or exists (
                select 1
                from public.instants i
                join public.instant_shares s on s.instant_id = i.id
                join public.group_members gm on gm.group_id = s.group_id
                where i.storage_path = name
                  and gm.friend_id = auth.uid()
            )
        )
    );
