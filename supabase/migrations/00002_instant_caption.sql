-- Adds an optional short caption/emoji to an instant, shown as an overlay
-- at the bottom of the photo (see InstantWidgetView). Kept short and
-- optional on purpose — this is a caption on a photo, not a message
-- thread; RLS already covers it since it's just another column on the
-- existing `instants` row.

alter table public.instants
    add column caption text;

alter table public.instants
    add constraint instants_caption_length check (char_length(caption) <= 60);
