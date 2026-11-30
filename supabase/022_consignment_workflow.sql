create table public.consignment_warehouses (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 2 and 100),
  address text not null check (length(trim(address)) between 5 and 240),
  instructions text not null default '' check (length(instructions) <= 500),
  active boolean not null default true
);
alter table public.consignment_warehouses enable row level security;
grant select on public.consignment_warehouses to anon, authenticated;
grant insert(name,address,instructions,active), update(name,address,instructions,active)
  on public.consignment_warehouses to authenticated;
create policy consignment_warehouse_active on public.consignment_warehouses
  for select to anon, authenticated using (active);
create policy consignment_warehouse_owner on public.consignment_warehouses
  for all to authenticated using ((select public.is_passy_owner()))
  with check ((select public.is_passy_owner()));

insert into public.consignment_warehouses(name,address) values
  ('Tòa Vinacomin', 'Tòa Vinacomin, Hà Nội'),
  ('Kho Bắc Ninh', '530 Nguyễn Trãi, Bắc Ninh');

alter table public.consignment_requests
  add column warehouse_id uuid references public.consignment_warehouses(id),
  drop constraint consignment_requests_warehouse_check,
  drop constraint consignment_requests_status_check,
  add constraint consignment_requests_warehouse_check check (
    warehouse_id is not null or warehouse in ('Tòa Vinacomin, Hà Nội','530 Nguyễn Trãi, Bắc Ninh')
  ),
  add constraint consignment_requests_status_check check (
    status in ('pending','reviewing','offered','accepted','received','listed','sold','paid','rejected','return_pending','returned','cancelled')
  );

create function private.snapshot_consignment_warehouse() returns trigger
language plpgsql set search_path = '' as $$
declare
  destination public.consignment_warehouses;
begin
  if new.warehouse_id is not null then
    select * into destination from public.consignment_warehouses
    where id = new.warehouse_id and active;
    if not found then raise exception 'Điểm tiếp nhận hiện không nhận đơn mới'; end if;
    new.warehouse := destination.address;
  elsif not exists (
    select 1 from public.consignment_warehouses where address = new.warehouse and active
  ) then
    raise exception 'Điểm tiếp nhận hiện không nhận đơn mới';
  end if;
  return new;
end;
$$;
revoke all on function private.snapshot_consignment_warehouse() from public;
create trigger snapshot_consignment_warehouse before insert on public.consignment_requests
  for each row execute function private.snapshot_consignment_warehouse();

alter policy consignment_staff_update on public.consignment_requests
  using (warehouse_id is null and (select public.has_passy_staff_permission('consignments')))
  with check (warehouse_id is null and (select public.has_passy_staff_permission('consignments')));

create table public.consignment_events (
  id bigint generated always as identity primary key,
  request_id uuid not null references public.consignment_requests(id) on delete cascade,
  status text not null,
  note text not null default '',
  created_at timestamptz not null default now()
);
create index consignment_events_by_request on public.consignment_events(request_id,id);
alter table public.consignment_events enable row level security;
grant select on public.consignment_events to authenticated;
create policy consignment_events_visible on public.consignment_events for select to authenticated using (
  exists(select 1 from public.consignment_requests r where r.id = request_id)
);

create function public.advance_consignment(
  request_id uuid, expected_status text, next_status text,
  customer_note text default '', sale_price bigint default null, fee bigint default null
) returns void language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  item public.consignment_requests;
  staff boolean := public.has_passy_staff_permission('consignments');
  message text := trim(coalesce(customer_note, ''));
  allowed boolean;
begin
  if actor is null then raise exception 'Cần đăng nhập' using errcode = '42501'; end if;
  select * into item from public.consignment_requests r where r.id = request_id for update;
  if not found or (item.owner_id <> actor and not staff) then
    raise exception 'Không có quyền xử lý yêu cầu' using errcode = '42501';
  end if;
  if item.status is distinct from expected_status then
    raise exception 'Trạng thái đã thay đổi. Hãy tải lại.';
  end if;
  allowed := case
    when item.owner_id = actor and next_status in ('accepted','cancelled') then
      (item.status = 'offered' and next_status = 'accepted')
      or (item.status in ('pending','reviewing','offered','accepted') and next_status = 'cancelled')
    when staff then case item.status
      when 'pending' then next_status in ('reviewing','rejected')
      when 'reviewing' then next_status in ('offered','rejected')
      when 'offered' then next_status in ('reviewing','rejected')
      when 'accepted' then next_status in ('received','reviewing','rejected')
      when 'received' then next_status in ('listed','return_pending')
      when 'listed' then next_status in ('sold','return_pending')
      when 'sold' then next_status = 'paid'
      when 'return_pending' then next_status = 'returned'
      else false end
    else false end;
  if allowed is distinct from true then raise exception 'Bước xử lý không hợp lệ'; end if;
  if length(message) > 500 then raise exception 'Ghi chú tối đa 500 ký tự'; end if;
  if next_status in ('offered','received','paid','rejected','return_pending','returned')
    and length(message) < 3 then
    raise exception 'Nhập ghi chú cho người gửi trước khi xác nhận';
  end if;
  if next_status = 'offered' and (sale_price is null or sale_price <= 0 or fee is null or fee not between 0 and sale_price) then
    raise exception 'Nhập giá bán và phí ký gửi hợp lệ';
  end if;
  update public.consignment_requests set
    status = next_status, updated_at = now(),
    agreed_sale_price = case when next_status = 'offered' then sale_price else item.agreed_sale_price end,
    commission_amount = case when next_status = 'offered' then fee else item.commission_amount end
  where id = item.id;
  insert into public.consignment_events(request_id,status,note) values(item.id,next_status,message);
  if staff and not (item.owner_id = actor and next_status in ('accepted','cancelled')) then
    insert into public.moderation_log(actor_id,action)
    values (actor, concat('Ký gửi ',item.id,' · ',item.status,' → ',next_status));
  end if;
end;
$$;
revoke all on function public.advance_consignment(uuid,text,text,text,bigint,bigint) from public, anon;
grant execute on function public.advance_consignment(uuid,text,text,text,bigint,bigint) to authenticated;
