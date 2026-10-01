-- Upload limits on both private buckets (2026-10-01, pre-App-Store).
-- Before this, any signed-in user could upload files of any size and type
-- into their own folder straight through the Storage API (bypassing the
-- app), eating the plan's storage quota.
--
-- The app only ever uploads JPEGs: instants are capped at 1600px
-- (InstantImageSpec, typically well under 1 MB at 0.8 quality) and
-- avatars at 512px — so these limits leave generous headroom.

update storage.buckets
set file_size_limit = 5 * 1024 * 1024,
    allowed_mime_types = array['image/jpeg']
where id = 'instant-photos';

update storage.buckets
set file_size_limit = 2 * 1024 * 1024,
    allowed_mime_types = array['image/jpeg']
where id = 'avatars';
