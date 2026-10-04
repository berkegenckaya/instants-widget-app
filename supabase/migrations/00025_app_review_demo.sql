-- App Review demo: a reviewer signs in with their own Apple ID, finds
-- @peekdemo and sends a friend request. This migration makes that
-- request instantly accepted (plus two more demo friends) and keeps the
-- demo accounts' photos "current" (inside the 2h widget/feed window)
-- while anyone is actually befriended with them.
--
-- Scope: only requests addressed to the user named 'peekdemo'. Nothing
-- else about friendships changes.
--
-- TO REMOVE after review:
--   select cron.unschedule('demo-refresh');
--   drop trigger if exists demo_auto_accept on public.friendships;
--   drop function if exists public.demo_auto_accept();
--   drop function if exists public.demo_refresh(boolean);
--   then delete the three demo accounts (peekdemo, demo.ada, demo.luca).

create or replace function public.demo_refresh(force boolean default false)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  d record;
  src record;
  new_id uuid;
  gid uuid;
begin
  if not force and not exists (
    select 1 from friendships f
    join profiles p on p.id = f.addressee_id and p.username = 'peekdemo'
    where f.status = 'accepted'
      and f.requester_id not in (select id from profiles where username in ('demo.ada','demo.luca'))
  ) then
    return;
  end if;

  for d in select id from profiles where username in ('peekdemo','demo.ada','demo.luca') loop
    select storage_path, caption into src
      from instants where user_id = d.id order by created_at desc limit 1;
    continue when src.storage_path is null;
    select id into gid from groups where owner_id = d.id and is_default;
    continue when gid is null;
    insert into instants (user_id, storage_path, caption)
      values (d.id, src.storage_path, src.caption) returning id into new_id;
    insert into instant_shares (instant_id, group_id) values (new_id, gid);
    -- keep the table small: drop this demo user's rows older than a day
    -- (the one just inserted is always the newest).
    delete from instants where user_id = d.id and created_at < now() - interval '1 day';
  end loop;
end $$;

revoke all on function public.demo_refresh(boolean) from public, anon, authenticated;

create or replace function public.demo_auto_accept()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  demo uuid;
  demo_group uuid;
  req_group uuid;
  o record;
  o_group uuid;
begin
  select id into demo from profiles where username = 'peekdemo';
  if demo is null or new.addressee_id <> demo or new.status <> 'pending' then
    return null;
  end if;

  update friendships set status = 'accepted', responded_at = now() where id = new.id;

  select id into demo_group from groups where owner_id = demo and is_default;
  select id into req_group from groups where owner_id = new.requester_id and is_default;
  if demo_group is not null then
    insert into group_members (group_id, friend_id) values (demo_group, new.requester_id) on conflict do nothing;
  end if;
  if req_group is not null then
    insert into group_members (group_id, friend_id) values (req_group, demo) on conflict do nothing;
  end if;

  -- the two other demo accounts befriend the reviewer too, so the feed,
  -- widget and groups aren't empty.
  for o in select id from profiles where username in ('demo.ada','demo.luca') loop
    insert into friendships (requester_id, addressee_id, status, responded_at)
      values (o.id, new.requester_id, 'accepted', now()) on conflict do nothing;
    select id into o_group from groups where owner_id = o.id and is_default;
    if o_group is not null then
      insert into group_members (group_id, friend_id) values (o_group, new.requester_id) on conflict do nothing;
    end if;
    if req_group is not null then
      insert into group_members (group_id, friend_id) values (req_group, o.id) on conflict do nothing;
    end if;
  end loop;

  perform public.demo_refresh(true);
  return null;
end $$;

revoke all on function public.demo_auto_accept() from public, anon, authenticated;

drop trigger if exists demo_auto_accept on public.friendships;
create trigger demo_auto_accept
  after insert on public.friendships
  for each row when (new.status = 'pending')
  execute function public.demo_auto_accept();

select cron.unschedule('demo-refresh') where exists (select 1 from cron.job where jobname = 'demo-refresh');
select cron.schedule('demo-refresh', '0 * * * *', 'select public.demo_refresh(false)');
