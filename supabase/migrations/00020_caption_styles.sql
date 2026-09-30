-- Locket-style styled captions (2026-09-30). A caption is still the one
-- short `caption` text (≤60 chars, 00002) — these columns only say how
-- to *draw* it, so the widget, feed and viewer render it natively
-- (crisp at any size) instead of it being baked into the photo pixels.
-- All nullable: a NULL kind is a plain caption, exactly like every
-- instant posted before this migration.
--
--   caption_kind   — which pill style: plain text, a star review, a
--                    place name, the post time, a streak count, the
--                    zodiac season, or one of the decorative presets.
--   caption_color  — background swatch, only meaningful for kind 'text'.
--   caption_rating — 1–5 stars, only meaningful for kind 'review'.
--
-- The app keeps working before this is applied: InstantRepository
-- retries the insert without these columns if PostgREST reports them
-- missing (the caption then shows as plain text).

alter table public.instants
    add column if not exists caption_kind text,
    add column if not exists caption_color text,
    add column if not exists caption_rating smallint;

alter table public.instants
    drop constraint if exists instants_caption_kind_valid,
    add constraint instants_caption_kind_valid check (
        caption_kind is null
        or caption_kind in ('text', 'review', 'location', 'time', 'streak', 'zodiac', 'party', 'ootd', 'miss_you')
    ),
    drop constraint if exists instants_caption_color_valid,
    add constraint instants_caption_color_valid check (
        caption_color is null or caption_color in ('dark', 'cream', 'gray', 'blue', 'sky')
    ),
    drop constraint if exists instants_caption_rating_valid,
    add constraint instants_caption_rating_valid check (
        caption_rating is null or caption_rating between 1 and 5
    );
