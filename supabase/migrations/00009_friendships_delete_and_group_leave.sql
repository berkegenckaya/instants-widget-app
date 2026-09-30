-- Two missing DELETE policies, found while planning "remove a friend":
--
-- 1. `friendships` never had a DELETE policy at all (00001_init.sql has
--    select/insert/update only). `FriendshipRepository.respond(accept:
--    false)` declines a request via `.delete()` — RLS has been silently
--    blocking that ever since Phase 3 (a blocked delete returns success
--    with zero rows affected, not an error, so it never surfaced — same
--    class of bug as the Storage DELETE gap fixed in 00003). Unfriending
--    an *accepted* friendship needs the same policy, so both are fixed
--    here together.
-- 2. `group_members` could only be deleted by a group's owner. Removing
--    a friend must also undo the mutual default-group membership set up
--    on accept (see FriendshipRepository.addEachOtherToDefaultGroups) —
--    which means removing *yourself* from a group someone else owns, not
--    possible under the existing owner-only delete policy.

create policy "participants can delete their own friendship rows"
    on public.friendships for delete
    to authenticated
    using (auth.uid() = requester_id or auth.uid() = addressee_id);

create policy "users can remove themselves from any group"
    on public.group_members for delete
    to authenticated
    using (friend_id = auth.uid());
