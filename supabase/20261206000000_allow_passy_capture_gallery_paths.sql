-- Allow gallery photos taken with the in-app Passy camera (-passy-capture suffix).
alter table public.listings drop constraint listing_gallery_uses_owner_storage;
alter table public.listings
  add constraint listing_gallery_uses_owner_storage check (
    cardinality(additional_image_paths) <= 9
    and array_position(additional_image_paths, null) is null
    and array_to_string(additional_image_paths, ',') ~ (
      '^(' || owner_id::text || '/[0-9]+-[0-9]+(-passy-capture)?[.](jpg|png|webp)(,|$))*$'
    )
  );
notify pgrst, 'reload schema';
