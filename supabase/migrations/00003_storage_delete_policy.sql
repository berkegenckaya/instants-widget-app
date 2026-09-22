-- Bug found while verifying Phase 4 (Capture & upload) against the live
-- project: 00001_init.sql only granted INSERT and SELECT on
-- storage.objects for the instant-photos bucket, no DELETE. Without this,
-- InstantRepository.postInstant()'s cleanup of the previous photo
-- silently no-ops (Storage's bulk-delete endpoint returns 200 with an
-- empty result — "nothing matched," not an error), so replaced photos
-- would leak in Storage forever instead of being removed. See CLAUDE.md
-- changelog for how this was caught.

create policy "users can delete their own instant photos"
    on storage.objects for delete
    to authenticated
    using (
        bucket_id = 'instant-photos'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

