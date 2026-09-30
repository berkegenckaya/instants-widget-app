-- Group streaks: "everyone in the group must post" model (confirmed with
-- the user — not pairwise/Snapchat-style, and not decoupled from the
-- widget's 2h visibility window, see FriendInstantsSyncService's doc
-- comment on `visibilityWindow` for why those two windows are deliberately
-- separate). A group's streak continues for a UTC calendar day only if
-- its owner AND every `group_members` row posted at least one instant
-- during that day — evaluated once a day by `evaluate_group_streaks()`,
-- not client-side, since a stable "yesterday was completed" needs to
-- survive across every device/session.

create table public.group_streaks (
    group_id uuid primary key references public.groups (id) on delete cascade,
    current_streak int not null default 0,
    last_completed_date date
);

alter table public.group_streaks enable row level security;

-- Only the cron-driven security-definer function below writes this
-- table — no insert/update/delete policy for ordinary users, deny by
-- default. Reads are open to the group's owner and its members, same
-- "who's allowed to know this group exists" shape as `groups`/
-- `group_members` elsewhere.
create policy "group owners and members can read their streaks"
    on public.group_streaks for select
    to authenticated
    using (
        exists (
            select 1 from public.groups g
            where g.id = group_streaks.group_id and g.owner_id = auth.uid()
        )
        or exists (
            select 1 from public.group_members gm
            where gm.group_id = group_streaks.group_id and gm.friend_id = auth.uid()
        )
    );

-- ---------------------------------------------------------------------
-- evaluate_group_streaks(): run once a day (see the pg_cron schedule
-- below). For every group, checks whether the owner and every member
-- posted at least one instant during the previous UTC calendar day. A
-- group with zero members (a brand-new "All Friends" group with no
-- friends added yet) just tracks the owner's own daily posting streak —
-- the "every member" check is vacuously true over an empty member set.
-- security definer so it can write group_streaks (which has no
-- ordinary-user write policy) and read every group/instant regardless
-- of RLS, since this is a scheduled system job, not a user request.
-- ---------------------------------------------------------------------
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
begin
    for g in select id, owner_id from public.groups loop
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
            insert into public.group_streaks (group_id, current_streak, last_completed_date)
            values (g.id, 1, completed_date)
            on conflict (group_id) do update
                set current_streak = case
                        -- Yesterday continues a streak only if the day
                        -- before it was also completed; otherwise this
                        -- restarts at 1.
                        when public.group_streaks.last_completed_date = completed_date - 1
                            then public.group_streaks.current_streak + 1
                        else 1
                    end,
                    last_completed_date = completed_date;
        else
            insert into public.group_streaks (group_id, current_streak, last_completed_date)
            values (g.id, 0, null)
            on conflict (group_id) do update
                set current_streak = 0;
                -- last_completed_date intentionally left as-is — a
                -- historical record of the last day the streak was alive.
        end if;
    end loop;
end;
$$;

-- Requires the pg_cron extension. On some Supabase projects this needs
-- enabling via Dashboard → Database → Extensions first if this
-- `create extension` line fails for a permissions reason — same kind of
-- per-project provisioning gap `00005`'s pg_net note already flags.
create extension if not exists pg_cron with schema extensions;

select cron.schedule(
    'evaluate-group-streaks-daily',
    '5 0 * * *', -- 00:05 UTC daily, just after the UTC day this evaluates rolls over
    $$ select public.evaluate_group_streaks(); $$
);
