-- Extends evaluate_group_streaks() (00012, still on its original
-- 00:05 UTC daily cron.schedule — `create or replace function` swaps
-- the body under the already-scheduled job, no re-scheduling needed,
-- same pattern 00013 already used) to also notify the whole group
-- (owner + every member) when a streak breaks (old_streak > 0, new
-- streak = 0) or crosses a fixed milestone (7/30/100 days) — both
-- confirmed with the user. Restructured to materialize old_streak
-- (read before the branch) and new_streak (computed explicitly, then
-- written) as plpgsql variables per group, so both are available for
-- comparison after the upsert — the original function never needed
-- this since it only ever wrote current_streak inline.

create or replace function public.evaluate_group_streaks()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    day_start timestamptz := date_trunc('day', now() at time zone 'utc') - interval '1 day';
    day_end timestamptz := date_trunc('day', now() at time zone 'utc');
    completed_date date := ((now() at time zone 'utc')::date) - 1;
    g record;
    everyone_posted boolean;
    old_streak int;
    new_streak int;
    was_completed_yesterday boolean;
    milestone int;
begin
    for g in select id, owner_id, name from public.groups loop
        select coalesce(current_streak, 0) into old_streak
        from public.group_streaks where group_id = g.id;
        old_streak := coalesce(old_streak, 0);

        select
            exists (
                select 1 from public.instants i
                where i.user_id = g.owner_id
                  and i.created_at >= day_start and i.created_at < day_end
            )
            and not exists (
                select 1 from public.group_members gm
                where gm.group_id = g.id
                  and not exists (
                      select 1 from public.instants i
                      where i.user_id = gm.friend_id
                        and i.created_at >= day_start and i.created_at < day_end
                  )
            )
        into everyone_posted;

        if everyone_posted then
            select exists (
                select 1 from public.group_streaks
                where group_id = g.id and last_completed_date = completed_date - 1
            ) into was_completed_yesterday;
            new_streak := case when was_completed_yesterday then old_streak + 1 else 1 end;

            insert into public.group_streaks (group_id, current_streak, last_completed_date)
            values (g.id, new_streak, completed_date)
            on conflict (group_id) do update
                set current_streak = new_streak, last_completed_date = completed_date;
        else
            new_streak := 0;
            insert into public.group_streaks (group_id, current_streak, last_completed_date)
            values (g.id, 0, null)
            on conflict (group_id) do update set current_streak = 0;
            -- last_completed_date intentionally left as-is on the else
            -- branch — a historical record of the last day it was alive.
        end if;

        if old_streak > 0 and new_streak = 0 then
            perform net.http_post(
                url := 'https://zhtwnwshwnbvawztmyja.supabase.co/functions/v1/notify-friends',
                body := jsonb_build_object('type', 'group_streak_broken', 'table', 'group_streak_broken', 'record', jsonb_build_object('group_id', g.id, 'old_streak', old_streak)),
                headers := jsonb_build_object('Content-Type', 'application/json')
            );
        end if;

        if new_streak > old_streak then
            foreach milestone in array array[7, 30, 100] loop
                if old_streak < milestone and new_streak >= milestone then
                    perform net.http_post(
                        url := 'https://zhtwnwshwnbvawztmyja.supabase.co/functions/v1/notify-friends',
                        body := jsonb_build_object('type', 'group_streak_milestone', 'table', 'group_streak_milestone', 'record', jsonb_build_object('group_id', g.id, 'streak', new_streak, 'milestone', milestone)),
                        headers := jsonb_build_object('Content-Type', 'application/json')
                    );
                end if;
            end loop;
        end if;
    end loop;
end;
$$;
