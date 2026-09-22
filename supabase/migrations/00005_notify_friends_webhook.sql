-- Wires supabase/functions/notify-friends to fire automatically on every
-- new instant, via Supabase's Database Webhooks mechanism (the
-- `supabase_functions.http_request` trigger function every Supabase
-- project ships with). This is the same thing the Dashboard's "Database
-- Webhooks" UI sets up — doing it here means it's reproducible from a
-- migration instead of a manual dashboard click.
--
-- The project ref in the URL is not a secret (it's just this project's
-- public identifier, same as what's in Config/Secrets.xcconfig's
-- SUPABASE_URL) — the function itself is what checks for real secrets
-- (APNs credentials) before doing anything.

create trigger "instants_notify_friends"
after insert on public.instants
for each row
execute function supabase_functions.http_request(
    'https://zhtwnwshwnbvawztmyja.supabase.co/functions/v1/notify-friends',
    'POST',
    '{"Content-Type":"application/json"}',
    '{}',
    '5000'
);
