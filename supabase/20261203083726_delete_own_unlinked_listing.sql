begin;

grant delete on public.listings to authenticated;

create policy listings_delete_owned_unmanaged
  on public.listings for delete to authenticated
  using (
    owner_id = (select auth.uid()) and not moderated
    and handled_by_passy is not true
  );

create function public.delete_own_listing(listing uuid)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin
  delete from public.listings where id = listing and owner_id = (select auth.uid());
  return found;
end;
$$;

revoke all on function public.delete_own_listing(uuid) from public, anon;
grant execute on function public.delete_own_listing(uuid) to authenticated;

commit;
