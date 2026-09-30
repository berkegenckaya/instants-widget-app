-- Mood emoji + avatar photo on profiles, "who saw it" (instant_views), and
-- emoji reactions (instant_reactions).

-- ---------------------------------------------------------------------
-- profiles: mood emoji. (The avatar reuses the existing avatar_url column,
-- which now holds a path inside the private `avatars` bucket.)
-- ---------------------------------------------------------------------
alter table public.profiles add column mood_emoji text;
alter table public.profiles
    add constraint profiles_mood_emoji_length
    check (mood_emoji is null or char_length(mood_emoji) <= 8);

-- ---------------------------------------------------------------------
-- avatars bucket — private, served via signed URLs. Readable by any
-- signed-in user (profiles themselves are readable by any signed-in
-- user, for friend search); writable only inside your own folder.
-- The folder name must be the LOWERCASE uid (same casing trap as 00001).
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('avatars', 'avatars', false)
on conflict (id) do nothing;

create policy "authenticated users can read avatars"
    on storage.objects for select to authenticated
    using (bucket_id = 'avatars');

create policy "users can upload their own avatar"
    on storage.objects for insert to authenticated
    with check (
        bucket_id = 'avatars'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

create policy "users can delete their own avatar"
    on storage.objects for delete to authenticated
    using (
        bucket_id = 'avatars'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

-- ---------------------------------------------------------------------
-- instant_views — one row per (instant, viewer). A "view" is an in-app
-- open or a widget tap-through; iOS cannot report a passive widget glance.
-- The insert check's subquery on `instants` runs under that table's RLS,
-- so you can only record a view of an instant you are allowed to see.
-- ---------------------------------------------------------------------
create table public.instant_views (
    instant_id uuid not null references public.instants (id) on delete cascade,
    viewer_id uuid not null references public.profiles (id) on delete cascade,
    viewed_at timestamptz not null default now(),
    primary key (instant_id, viewer_id)
);

alter table public.instant_views enable row level security;

create policy "viewers can record their own views of visible instants"
    on public.instant_views for insert to authenticated
    with check (
        viewer_id = auth.uid()
        and exists (select 1 from public.instants i where i.id = instant_views.instant_id)
    );

-- owns_instant is security definer (see 00007) — avoids an RLS cycle.
create policy "viewers and posters can read views"
    on public.instant_views for select to authenticated
    using (viewer_id = auth.uid() or public.owns_instant(instant_id));

-- ---------------------------------------------------------------------
-- instant_reactions — at most one emoji per user per instant.
-- ---------------------------------------------------------------------
create table public.instant_reactions (
    instant_id uuid not null references public.instants (id) on delete cascade,
    user_id uuid not null references public.profiles (id) on delete cascade,
    emoji text not null check (char_length(emoji) between 1 and 8),
    created_at timestamptz not null default now(),
    primary key (instant_id, user_id)
);

alter table public.instant_reactions enable row level security;

create policy "users can react to visible instants"
    on public.instant_reactions for insert to authenticated
    with check (
        user_id = auth.uid()
        and exists (select 1 from public.instants i where i.id = instant_reactions.instant_id)
    );

create policy "users can change their own reaction"
    on public.instant_reactions for update to authenticated
    using (user_id = auth.uid())
    with check (
        user_id = auth.uid()
        and exists (select 1 from public.instants i where i.id = instant_reactions.instant_id)
    );

create policy "users can remove their own reaction"
    on public.instant_reactions for delete to authenticated
    using (user_id = auth.uid());

create policy "reactors and posters can read reactions"
    on public.instant_reactions for select to authenticated
    using (user_id = auth.uid() or public.owns_instant(instant_id));
