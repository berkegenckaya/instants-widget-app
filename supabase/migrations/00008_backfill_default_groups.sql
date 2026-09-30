-- Backfill for accounts that predate 00006: a default "All Friends"
-- group is only ever created when a user *claims a username*
-- (ProfileRepository.claimUsername -> ensureDefaultGroup()) or when a
-- *new* friendship is accepted (FriendshipRepository.respond). Every
-- profile/friendship that already existed before 00006 shipped never
-- got one, so those users see "no groups yet" and can't be shared to at
-- all — found via live device testing, not while planning. This is a
-- one-time backfill; new users/friendships already get this via the
-- app-side logic described above.

insert into public.groups (owner_id, name, is_default)
select p.id, 'All Friends', true
from public.profiles p
where not exists (
    select 1 from public.groups g where g.owner_id = p.id and g.is_default = true
);

insert into public.group_members (group_id, friend_id)
select g.id, f.addressee_id
from public.friendships f
join public.groups g on g.owner_id = f.requester_id and g.is_default = true
where f.status = 'accepted'
on conflict do nothing;

insert into public.group_members (group_id, friend_id)
select g.id, f.requester_id
from public.friendships f
join public.groups g on g.owner_id = f.addressee_id and g.is_default = true
where f.status = 'accepted'
on conflict do nothing;
