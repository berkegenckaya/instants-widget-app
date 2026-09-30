-- Extends the Phase 6 push pipeline (see 00005/00013) to one more event:
-- someone reacting to your instant. Hits the same already-deployed
-- notify-friends function, dispatching on table = 'instant_reactions'.
--
-- INSERT-only, deliberately NOT also wired on UPDATE:
-- ReactionRepository.react upserts on the (instant_id, user_id) primary
-- key (see 00011), so a reactor simply changing their emoji goes through
-- the UPDATE path, not INSERT. Notifying the poster again on every emoji
-- change would be spammy for no real benefit — only the first reaction
-- from a given user is a genuinely "new" event worth a push.

create or replace function public.notify_reaction_webhook()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    perform net.http_post(
        url := 'https://zhtwnwshwnbvawztmyja.supabase.co/functions/v1/notify-friends',
        body := jsonb_build_object('type', 'INSERT', 'table', 'instant_reactions', 'record', to_jsonb(new)),
        headers := jsonb_build_object('Content-Type', 'application/json')
    );
    return new;
end;
$$;

drop trigger if exists "instant_reactions_notify" on public.instant_reactions;
create trigger "instant_reactions_notify"
after insert on public.instant_reactions
for each row
execute function public.notify_reaction_webhook();
