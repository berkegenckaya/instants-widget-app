-- Usernames unique regardless of case ("Berke" and "berke" were two
-- different accounts). The app now only accepts lowercase letters,
-- digits, "." and "_" for new/changed usernames (see `UsernameRules`).
--
-- Kept separate from 00018 on purpose: if two existing accounts already
-- differ only by case, this index fails to build — rename one of them
-- first (query below), then re-run. 00018 is unaffected either way.
--
--   select lower(username), array_agg(username)
--   from public.profiles group by 1 having count(*) > 1;

create unique index if not exists profiles_username_lower_unique
    on public.profiles (lower(username));
