-- Allow any authenticated user to read approved testimonials (anonymized)
-- Issue #267: Admin moderation for app reviews and approved testimonial reads
--
-- The user-facing testimonial feature reads approved reviews that have
-- consent_public_testimonial = true. RLS currently restricts select to
-- "own reviews" and "admin view all". This adds a third policy so any
-- authenticated user can fetch approved testimonials for display.

create policy "Authenticated users can view approved testimonials"
  on public.app_reviews for select to authenticated
  using (
    moderation_status = 'approved'
    and consent_public_testimonial = true
  );
