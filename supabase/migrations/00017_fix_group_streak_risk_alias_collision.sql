-- Real bug found by actually invoking notify_groups_at_risk() (00015)
-- against the live project: it errored on every call with
-- `record "g" is not assigned yet` — the function used `g` as BOTH the
-- FOR loop's record variable name AND the join alias for
-- `public.groups` in the very same query
-- (`join public.groups g on g.id = gs.group_id`). plpgsql substitutes
-- bound variable names into the query text it plans, so aliasing a
-- table to the same name as the not-yet-bound loop variable it's
-- inside of is a genuine collision, not just a style nit — the
-- function could never have successfully run since 00015 was written.
-- Fixed by renaming the join alias to `grp`, leaving the loop variable
-- `g` alone. `create or replace function` swaps the body under the
-- already-scheduled `notify-groups-at-risk-daily` cron job (00015) —
-- no re-scheduling needed, same pattern 00013/00016 already used.

create or replace function public.notify_groups_at_risk()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    day_start timestamptz := date_trunc('day', now() at time zone 'utc');
    g record;
    everyone_posted_today boolean;
begin
    for g in
        select gs.group_id, grp.owner_id, grp.name
        from public.group_streaks gs
        join public.groups grp on grp.id = gs.group_id
        where gs.current_streak > 0
    loop
        select
            exists (
                select 1 from public.instants i
                where i.user_id = g.owner_id and i.created_at >= day_start
            )
            and not exists (
                select 1 from public.group_members gm
                where gm.group_id = g.group_id
                  and not exists (
                      select 1 from public.instants i
                      where i.user_id = gm.friend_id and i.created_at >= day_start
                  )
            )
        into everyone_posted_today;

        if not everyone_posted_today then
            perform net.http_post(
                url := 'https://zhtwnwshwnbvawztmyja.supabase.co/functions/v1/notify-friends',
                body := jsonb_build_object('type', 'group_streak_risk', 'table', 'group_streak_risk', 'record', jsonb_build_object('group_id', g.group_id)),
                headers := jsonb_build_object('Content-Type', 'application/json')
            );
        end if;
    end loop;
end;
$$;
