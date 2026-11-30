alter table public.listings add column video_path text
  check (video_path is null or video_path ~ ('^' || owner_id::text || '/[0-9]+[.](mp4|webm)$'));
alter table public.consignment_requests add column media_paths text[] not null default '{}'
  check (cardinality(media_paths) <= 6);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('listing-videos', 'listing-videos', true, 20971520, array['video/mp4','video/webm']),
  ('consignment-media', 'consignment-media', false, 20971520,
    array['image/jpeg','image/png','image/webp','video/mp4','video/webm']);

create policy passy_media_upload on storage.objects for insert to authenticated
  with check (bucket_id in ('listing-videos','consignment-media')
    and (storage.foldername(name))[1] = auth.uid()::text);

create policy passy_media_select on storage.objects for select to authenticated
  using (bucket_id in ('listing-videos','consignment-media')
    and ((storage.foldername(name))[1] = auth.uid()::text
      or (bucket_id = 'consignment-media' and (public.is_moderator() or public.is_passy_owner()))));

create policy passy_media_remove on storage.objects for delete to authenticated
  using (bucket_id in ('listing-videos','consignment-media')
    and (storage.foldername(name))[1] = auth.uid()::text);
