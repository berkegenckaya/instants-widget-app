-- Daily "your group's streak is at risk" push — group_streaks.
-- current_streak > 0 and today's UTC calendar day isn't yet fully
-- covered by owner + every member, checked once daily at 20:00 UTC —
-- one hour before StreakReminderScheduler's own 21:00 UTC local
-- reminder (hoursBeforeUTCRollover = 3, see that type), five hours
-- before evaluate_group_streaks()'s 00:05 UTC rollover (00012).
-- Deliberately staggered, not simultaneous: this 20:00 UTC group-wide
-- push ("someone in your group hasn't posted yet") is the broader
-- heads-up sent to everyone in the group; the 21:00 UTC local reminder
-- an hour later is the sharper "specifically you" nudge for whoever is
-- themselves the gap. Recipients are the whole group (owner + every
-- member), not just whoever hasn't posted — confirmed with the user.
--
-- Reuses the exact "everyone posted" completion check
-- evaluate_group_streaks() already uses, just against TODAY's
-- in-progress day instead of yesterday's completed one.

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
        select gs.group_id, g.owner_id, g.name
        from public.group_streaks gs
        join public.groups g on g.id = gs.group_id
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

-- pg_cron and pg_net are already enabled (00012/00005) — no new
-- extension step needed.
select cron.schedule(
    'notify-groups-at-risk-daily',
    '0 20 * * *', -- 20:00 UTC daily
    $$ select public.notify_groups_at_risk(); $$
);
