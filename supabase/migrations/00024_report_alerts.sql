-- Push the app's moderator (the developer) whenever a report is filed, so
-- the Terms' "reports are reviewed within 24 hours" promise is keepable
-- (App Review Guideline 1.2). Reports were only ever written to the
-- `reports` table, with nothing telling anyone a new one existed.
--
-- One-time setup after applying — your own profile id (Supabase
-- Dashboard → Table Editor → profiles, find your username):
--
--   insert into private.app_secrets (name, value)
--   values ('moderator_user_id', '<your profile uuid>')
--   on conflict (name) do update set value = excluded.value;
--
-- Until that row exists the trigger does nothing. Requires 00022.

create or replace function public.notify_report_webhook()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
    moderator text;
begin
    select value into moderator from private.app_secrets where name = 'moderator_user_id';
    if moderator is not null then
        perform net.http_post(
            url := 'https://zhtwnwshwnbvawztmyja.supabase.co/functions/v1/notify-friends',
            body := jsonb_build_object(
                'type', 'INSERT',
                'table', 'reports',
                'record', to_jsonb(new) || jsonb_build_object('moderator_id', moderator)
            ),
            headers := public.notify_webhook_headers()
        );
    end if;
    return new;
end;
$$;

drop trigger if exists reports_notify_moderator on public.reports;
create trigger reports_notify_moderator
    after insert on public.reports
    for each row execute function public.notify_report_webhook();
