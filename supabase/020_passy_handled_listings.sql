alter table public.listings
  add column handled_by_passy boolean not null default false;

create function private.set_listing_passy_handled()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.handled_by_passy := coalesce(new.owner_id = auth.uid(), false)
      and public.is_moderator();
  elsif new.owner_id is distinct from old.owner_id then
    new.handled_by_passy := false;
  else
    new.handled_by_passy := old.handled_by_passy;
  end if;
  return new;
end;
$$;

revoke all on function private.set_listing_passy_handled() from public;

create trigger set_listing_passy_handled
  before insert or update on public.listings
  for each row execute function private.set_listing_passy_handled();
