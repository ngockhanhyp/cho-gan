-- Owner-only helper so owner-sheet-export can read photo paths (service_role has no SELECT on these tables).
create function public.owner_export_media(resource text, ids uuid[])
returns table(id uuid, paths text[]) language plpgsql security definer set search_path = '' as $$
begin
  if not exists (
    select 1 from auth.users u join public.admin_emails a on lower(a.email)=lower(u.email)
    where u.id=auth.uid() and u.email_confirmed_at is not null
  ) then
    raise exception 'Chỉ chủ nền tảng được thao tác' using errcode='42501';
  end if;
  if cardinality(ids) > 5000 then raise exception 'Quá nhiều bản ghi'; end if;
  if resource = 'listings' then
    return query select l.id, array_remove(array_prepend(l.image_path, l.additional_image_paths), '')
      from public.listings l where l.id = any(ids);
  elsif resource = 'consignment_requests' then
    return query select c.id, c.media_paths from public.consignment_requests c where c.id = any(ids);
  end if;
end $$;
revoke all on function public.owner_export_media(text, uuid[]) from public, anon;
grant execute on function public.owner_export_media(text, uuid[]) to authenticated;
notify pgrst, 'reload schema';
