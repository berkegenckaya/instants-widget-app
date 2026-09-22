-- Phase 6: device push tokens, so the notify-friends Edge Function knows
-- where to send a silent push when someone posts a new instant. One row
-- per (user, device) — a user can be signed in on multiple devices.

create table public.device_tokens (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.profiles (id) on delete cascade,
    token text not null,
    -- 'development' vs 'production' APNs environment — a debug build's
    -- token only works against the sandbox APNs server, so the sender
    -- needs to know which one to use.
    environment text not null check (environment in ('development', 'production')),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (user_id, token)
);

alter table public.device_tokens enable row level security;

-- Users manage only their own tokens. Deliberately no SELECT policy for
-- other users — only the Edge Function (via the service role key, which
-- bypasses RLS entirely) needs to read across users to fan out a push.
create policy "users can insert their own device tokens"
    on public.device_tokens for insert
    to authenticated
    with check (auth.uid() = user_id);

create policy "users can update their own device tokens"
    on public.device_tokens for update
    to authenticated
    using (auth.uid() = user_id)
    with check (auth.uid() = user_id);

create policy "users can delete their own device tokens"
    on public.device_tokens for delete
    to authenticated
    using (auth.uid() = user_id);

create policy "users can read their own device tokens"
    on public.device_tokens for select
    to authenticated
    using (auth.uid() = user_id);
