-- Retain past agreements, but enforce the cap whenever a new commission is set.
create function private.enforce_consignment_commission_cap() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.commission_amount > 450000
    and (tg_op = 'INSERT' or new.commission_amount is distinct from old.commission_amount) then
    raise exception 'Hoa hồng tối đa cho mỗi món là 450.000 đ.';
  end if;
  return new;
end;
$$;

revoke all on function private.enforce_consignment_commission_cap() from public, anon, authenticated;

create trigger consignment_commission_cap
  before insert or update of commission_amount on public.consignment_requests
  for each row execute function private.enforce_consignment_commission_cap();
