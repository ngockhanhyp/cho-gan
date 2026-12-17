-- Keep owner RLS, moderation and transaction lifecycle guards in place.
-- An existing cover can become a gallery photo, including staff-supplied
-- covers and old single-image uploads with no numeric gallery suffix.
alter table public.listings drop constraint listing_gallery_uses_owner_storage;
alter table public.listings add constraint listing_gallery_uses_owner_storage check (
  cardinality(additional_image_paths) <= 9 and array_position(additional_image_paths,null) is null
  and array_to_string(additional_image_paths, ',') ~
  '^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9]+(-[0-9]+|-video-cover)?(-passy-capture)?(-feed-v1)?[.](jpg|jpeg|png|webp)(,|$))*$'
);

create or replace function private.listing_gallery_owner_folder()
returns trigger language plpgsql security definer set search_path='' as $$
declare
  p text;
  actor uuid := auth.uid();
  existing text[] := '{}';
begin
  if actor is null then return new; end if;
  if tg_op='UPDATE' then
    existing := array_remove(array_prepend(old.image_path,old.additional_image_paths),null);
  end if;
  foreach p in array array_prepend(new.image_path,new.additional_image_paths) loop
    if p = any(existing) then continue; end if;
    if split_part(p,'/',1) <> new.owner_id::text and
       not (split_part(p,'/',1)=actor::text and coalesce(public.has_permission('listings.moderate'),false)) then
      raise exception 'Ảnh phải thuộc chủ tin' using errcode='42501';
    end if;
    if tg_op='UPDATE' and not exists (
      select 1 from storage.objects where bucket_id='listing-images' and name=p
    ) then raise exception 'Ảnh chưa được tải lên Passy'; end if;
  end loop;
  if tg_op='UPDATE' and new.video_path is not null and new.video_path is distinct from old.video_path
    and not exists (select 1 from storage.objects where bucket_id='listing-videos' and name=new.video_path)
    then raise exception 'Video chưa được tải lên Passy'; end if;
  return new;
end $$;
drop trigger listing_gallery_owner_folder on public.listings;
create trigger listing_gallery_owner_folder before insert or update of image_path,additional_image_paths,video_path
 on public.listings for each row execute function private.listing_gallery_owner_folder();
grant update(accepts_offers,image_path,additional_image_paths,video_path) on public.listings to authenticated;
notify pgrst,'reload schema';
