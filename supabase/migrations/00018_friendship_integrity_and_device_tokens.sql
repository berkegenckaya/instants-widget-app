-- Friendship integrity + device-token ownership. Found in the 2026-09-30
-- full logic review (see CLAUDE.md changelog of that date).
--
-- 1. SECURITY: only the *addressee* may accept a request. The original
--    00001 update policy let either participant change `status`, so a
--    requester could accept their own request via the REST API (no app
--    change needed), then use 00006's "add yourself to an accepted
--    friend's default group" policy to start seeing the other person's
--    instants without their consent.
-- 2. One friendship per pair, regardless of direction. `unique
--    (requester_id, addressee_id)` is one-directional: A→B and B→A could
--    both exist (both people tapping "Add"), and once both were accepted
--    the app listed the friend twice and crashed building a dictionary
--    keyed by friend id. Existing reverse duplicates are collapsed first
--    (keeping an accepted row over a pending one, then the oldest).
-- 3. Ending a friendship (unfriend, block, decline) removes each person
--    from *every* group the other owns. The client could only clean up
--    groups it can see (its own + the other's default group), so a custom
--    group the other person had added you to kept granting visibility of
--    their instants via RLS after unfriending. Done server-side as a
--    trigger so it can't be skipped or half-applied.
-- 4. A device token belongs to exactly one account. `unique (user_id,
--    token)` let the same phone stay registered for a previous account
--    after sign-out/sign-in, so that account's pushes (with friends'
--    names) kept arriving. `register_device_token` removes the token from
--    any other account while registering it for the caller.

-- 1 ---------------------------------------------------------------------
drop policy if exists "participants can update friendship status" on public.friendships;

create policy "addressee can respond to a friend request"
    on public.friendships for update
    to authenticated
    using (auth.uid() = addressee_id)
    with check (auth.uid() = addressee_id);

-- 2 ---------------------------------------------------------------------
delete from public.friendships f
using public.friendships other
where f.id <> other.id
  and f.requester_id = other.addressee_id
  and f.addressee_id = other.requester_id
  and (
      (other.status = 'accepted' and f.status <> 'accepted')
      or (other.status = f.status and (other.created_at, other.id) < (f.created_at, f.id))
  );

create unique index if not exists friendships_unique_unordered_pair
    on public.friendships (least(requester_id, addressee_id), greatest(requester_id, addressee_id));

-- 3 ---------------------------------------------------------------------
create or replace function public.cleanup_groups_after_friendship_end()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    delete from public.group_members gm
    using public.groups g
    where gm.group_id = g.id
      and (
          (g.owner_id = old.requester_id and gm.friend_id = old.addressee_id)
          or (g.owner_id = old.addressee_id and gm.friend_id = old.requester_id)
      );
    return old;
end;
$$;

drop trigger if exists friendships_cleanup_groups on public.friendships;
create trigger friendships_cleanup_groups
    after delete on public.friendships
    for each row execute function public.cleanup_groups_after_friendship_end();

-- 4 ---------------------------------------------------------------------
create or replace function public.register_device_token(p_token text, p_environment text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
    if auth.uid() is null then
        raise exception 'not signed in';
    end if;
    delete from public.device_tokens where token = p_token and user_id <> auth.uid();
    insert into public.device_tokens (user_id, token, environment, updated_at)
    values (auth.uid(), p_token, p_environment, now())
    on conflict (user_id, token)
    do update set environment = excluded.environment, updated_at = now();
end;
$$;

revoke all on function public.register_device_token(text, text) from public, anon;
grant execute on function public.register_device_token(text, text) to authenticated;
