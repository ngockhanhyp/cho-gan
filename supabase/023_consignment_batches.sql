alter table public.consignment_requests
  add column batch_id uuid,
  add column item_number smallint,
  add column contact_name text,
  add column contact_email text,
  add column handoff_method text,
  add column pickup_address text,
  add column pickup_lat double precision,
  add column pickup_lng double precision,
  add constraint consignment_batch_fields check (
    (batch_id is null and item_number is null and handoff_method is null
      and contact_name is null and contact_email is null
      and pickup_address is null and pickup_lat is null and pickup_lng is null)
    or (batch_id is not null and item_number is not null and item_number between 1 and 20
      and warehouse_id is not null and asking_price is not null and asking_price between 1 and 999999999999
      and contact is not null and char_length(contact) between 5 and 160
      and contact_name is not null and char_length(contact_name) between 1 and 160
      and (contact_email is null or char_length(contact_email) between 3 and 254)
      and handoff_method is not null and handoff_method in ('self_ship','passy_pickup','dropoff')
      and ((handoff_method = 'passy_pickup' and pickup_address is not null
        and char_length(pickup_address) between 5 and 500
        and ((pickup_lat is null and pickup_lng is null)
          or (pickup_lat is not null and pickup_lng is not null
            and pickup_lat between -90 and 90 and pickup_lng between -180 and 180)))
        or (handoff_method <> 'passy_pickup' and pickup_address is null
          and pickup_lat is null and pickup_lng is null)))
  );

create unique index consignment_batch_item
  on public.consignment_requests(owner_id,batch_id,item_number) where batch_id is not null;

create function private.validate_consignment_batch_media() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.batch_id is not null and (
    cardinality(new.media_paths) > 5 or exists (
      select 1 from unnest(new.media_paths) path
      where path is null or path !~ (
        '^' || new.owner_id || '/' || new.batch_id || '-' || new.item_number || '-[1-5]-[0-9]+[.](jpeg|png|webp)$'
      ) or not exists (
        select 1 from storage.objects object
        where object.bucket_id = 'consignment-media' and object.name = path
      )
    )
  ) then raise exception 'Ảnh ký gửi không hợp lệ'; end if;
  return new;
end;
$$;
revoke all on function private.validate_consignment_batch_media() from public;
create trigger validate_consignment_batch_media before insert on public.consignment_requests
  for each row execute function private.validate_consignment_batch_media();

create function public.submit_consignment_batch(
  submission_id uuid, items jsonb, name text, phone text, email text,
  method text, destination_id uuid, address text default null,
  latitude double precision default null, longitude double precision default null
) returns uuid language plpgsql security invoker set search_path = '' as $$
declare
  actor uuid := auth.uid();
  destination public.consignment_warehouses;
begin
  if actor is null then raise exception 'Cần đăng nhập' using errcode = '42501'; end if;
  if submission_id is null then raise exception 'Thiếu mã đơn ký gửi'; end if;
  perform pg_advisory_xact_lock(hashtextextended(actor::text || ':' || submission_id::text, 0));
  if exists (select 1 from public.consignment_requests
    where owner_id = actor and batch_id = submission_id) then
    return submission_id;
  end if;

  if jsonb_typeof(items) is distinct from 'array' then
    raise exception 'Danh sách món không hợp lệ';
  end if;
  if jsonb_array_length(items) not between 1 and 20 then
    raise exception 'Mỗi đơn nhận từ 1 đến 20 món';
  end if;
  if char_length(trim(coalesce(name,''))) not between 1 and 160
    or char_length(trim(coalesce(phone,''))) not between 5 and 160
    or char_length(trim(coalesce(email,''))) > 254 then
    raise exception 'Kiểm tra tên và thông tin liên hệ';
  end if;
  if method is null or method not in ('self_ship','passy_pickup','dropoff') then
    raise exception 'Chọn phương thức bàn giao';
  end if;
  if method = 'passy_pickup' and char_length(trim(coalesce(address,''))) not between 5 and 500 then
    raise exception 'Nhập địa chỉ Passy đến lấy';
  end if;
  select * into destination from public.consignment_warehouses w
    where w.active and (w.id = destination_id or (destination_id is null and method = 'passy_pickup'))
    order by w.name, w.id limit 1;
  if not found then raise exception 'Chọn điểm tiếp nhận đang hoạt động'; end if;

  insert into public.consignment_requests (
    owner_id, title, description, asking_price, warehouse, warehouse_id, contact, media_paths,
    batch_id, item_number, contact_name, contact_email, handoff_method, pickup_address, pickup_lat, pickup_lng
  )
  select actor, trim(item->>'title'), trim(item->>'description'), (item->>'price')::bigint,
    destination.address, destination.id, trim(phone),
    array(select jsonb_array_elements_text(coalesce(item->'media_paths','[]'::jsonb))),
    submission_id, position, trim(name), nullif(trim(email),''), method,
    case when method = 'passy_pickup' then trim(address) end,
    case when method = 'passy_pickup' then latitude end,
    case when method = 'passy_pickup' then longitude end
  from jsonb_array_elements(items) with ordinality as entry(item,position);
  return submission_id;
end;
$$;
revoke all on function public.submit_consignment_batch(uuid,jsonb,text,text,text,text,uuid,text,double precision,double precision) from public, anon;
grant execute on function public.submit_consignment_batch(uuid,jsonb,text,text,text,text,uuid,text,double precision,double precision) to authenticated;
