-- Fix authenticated Storage reads without exposing private profile columns.
--
-- The profile-media policy introduced by 20270116000000_security_hardening
-- reads public.profiles directly. Authenticated users intentionally have only
-- SELECT(id) on that table (20261119200000_restore_profile_write_privilege),
-- so PostgreSQL can raise 42501 while evaluating the permissive storage
-- policies. That error also prevents otherwise valid post-media and
-- status-media signed-URL reads.
--
-- visible_profiles is the existing security-definer privacy boundary. It
-- exposes the id/photo_visibility values needed by this policy while keeping
-- the rest of profiles private. Re-create the policy rather than editing an
-- already-applied migration; rerunning this migration is idempotent.

do $$
begin
  -- Some isolated migration fixtures do not install the Storage schema.
  if to_regclass('storage.objects') is not null then
    execute $policy$
      drop policy if exists "Users read visible profile media" on storage.objects;
    $policy$;

    execute $policy$
      create policy "Users read visible profile media"
      on storage.objects for select to authenticated
using (
        bucket_id = 'profile-media'
        and exists (
          select 1
          from public.visible_profiles p
          where p.id = ((storage.foldername(storage.objects.name))[1])::uuid
            and (
              p.id = (select auth.uid())
              or p.photo_visibility = 'everyone'
              or (
                p.photo_visibility = 'contacts'
                and public.shares_conversation((select auth.uid()), p.id)
              )
            )
        )
      );
    $policy$;
  end if;
end $$;

notify pgrst, 'reload schema';
