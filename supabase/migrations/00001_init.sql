-- Initial schema: profiles, friendships, instants, storage bucket, and the
-- RLS policies that are the app's entire access-control system. See
-- CLAUDE.md "Data model & access control" for the reasoning.

-- ---------------------------------------------------------------------
-- profiles
-- ---------------------------------------------------------------------
create table public.profiles (
    id uuid primary key references auth.users (id) on delete cascade,
    username text not null unique,
    display_name text,
    avatar_url text,
    created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

-- Anyone signed in can look up profiles by username (needed for friend
-- search) and see any profile's public fields.
create policy "profiles are readable by any authenticated user"
    on public.profiles for select
    to authenticated
    using (true);

create policy "users can insert their own profile"
    on public.profiles for insert
    to authenticated
    with check (auth.uid() = id);

create policy "users can update their own profile"
    on public.profiles for update
    to authenticated
    using (auth.uid() = id)
    with check (auth.uid() = id);

-- ---------------------------------------------------------------------
-- friendships
-- ---------------------------------------------------------------------
create table public.friendships (
    id uuid primary key default gen_random_uuid(),
    requester_id uuid not null references public.profiles (id) on delete cascade,
    addressee_id uuid not null references public.profiles (id) on delete cascade,
    status text not null check (status in ('pending', 'accepted', 'blocked')),
    created_at timestamptz not null default now(),
    responded_at timestamptz,
    constraint friendships_not_self check (requester_id <> addressee_id),
    constraint friendships_unique_pair unique (requester_id, addressee_id)
);

alter table public.friendships enable row level security;

-- A user can see a friendship row only if they're one of the two parties.
create policy "friendships are readable by participants"
    on public.friendships for select
    to authenticated
    using (auth.uid() = requester_id or auth.uid() = addressee_id);

create policy "users can send a friend request as themselves"
    on public.friendships for insert
    to authenticated
    with check (auth.uid() = requester_id);

-- Either party can update status (accept/decline/block).
create policy "participants can update friendship status"
    on public.friendships for update
    to authenticated
    using (auth.uid() = requester_id or auth.uid() = addressee_id)
    with check (auth.uid() = requester_id or auth.uid() = addressee_id);

-- ---------------------------------------------------------------------
-- instants
-- ---------------------------------------------------------------------
create table public.instants (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.profiles (id) on delete cascade,
    storage_path text not null,
    created_at timestamptz not null default now()
);

alter table public.instants enable row level security;

-- The core access rule of the whole app: a user can read another user's
-- instant only if there's an accepted friendship between them (in either
-- direction), or it's their own instant.
create policy "instants are readable by accepted friends"
    on public.instants for select
    to authenticated
    using (
        auth.uid() = user_id
        or exists (
            select 1
            from public.friendships f
            where f.status = 'accepted'
              and (
                  (f.requester_id = auth.uid() and f.addressee_id = instants.user_id)
                  or (f.addressee_id = auth.uid() and f.requester_id = instants.user_id)
              )
        )
    );

create policy "users can insert their own instant"
    on public.instants for insert
    to authenticated
    with check (auth.uid() = user_id);

create policy "users can delete their own instant"
    on public.instants for delete
    to authenticated
    using (auth.uid() = user_id);

-- ---------------------------------------------------------------------
-- Storage: private bucket for instant photos, served via signed URLs only.
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('instant-photos', 'instant-photos', false)
on conflict (id) do nothing;

-- Users may only upload into a path prefixed with their own user id
-- (e.g. "<user_id>/<instant_id>.jpg"), enforced by object name convention.
create policy "users can upload their own instant photos"
    on storage.objects for insert
    to authenticated
    with check (
        bucket_id = 'instant-photos'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

create policy "accepted friends can read instant photos"
    on storage.objects for select
    to authenticated
    using (
        bucket_id = 'instant-photos'
        and (
            (storage.foldername(name))[1] = auth.uid()::text
            or exists (
                select 1
                from public.friendships f
                where f.status = 'accepted'
                  and (
                      (f.requester_id = auth.uid() and f.addressee_id::text = (storage.foldername(name))[1])
                      or (f.addressee_id = auth.uid() and f.requester_id::text = (storage.foldername(name))[1])
                  )
            )
        )
    );
