-- Keep rounded columns for older clients, but measure from the public map pin.
create or replace function public.nearby_market_listings(lat double precision, lng double precision,
  km integer, term text default '', kind text default '', sale_mode text default '')
returns setof jsonb language sql stable security invoker set search_path='' as $$
  with candidates as materialized (
    select l.* from public.listings l where km in (3,10,30)
      and lat between -90 and 90 and lng between -180 and 180
      and l.pickup_lat between lat-km/110.0-0.01 and lat+km/110.0+0.01
      and not l.moderated and l.status='available'
      and (kind='' or l.category=kind)
      and strpos(lower(l.title),lower(term))>0
      and (sale_mode='' or (l.price=0 or l.category='Cho tặng')=(sale_mode='gift'))
  )
  select to_jsonb(l) || jsonb_build_object('_stagePin',to_jsonb(pin),'distance_km',round(d.k::numeric,1),
    'profiles', jsonb_build_object('name',p.name))
  from candidates l join public.stage_map_pins(array(select id from candidates)) pin on pin.id=l.id join public.profiles p on p.id=l.owner_id
  cross join lateral (select 12742 * asin(sqrt(least(1::double precision,
    power(sin(radians(pin.lat - $1)/2),2) +
    cos(radians($1))*cos(radians(pin.lat))*
    power(sin(radians(pin.lng - $2)/2),2)))) as k) d
  where d.k<=km
  order by d.k,l.created_at desc,l.id limit 200;
$$;
revoke all on function public.nearby_market_listings(double precision,double precision,integer,text,text,text) from public;
grant execute on function public.nearby_market_listings(double precision,double precision,integer,text,text,text) to anon,authenticated;

create or replace function public.owner_import_listings(batch uuid, listings jsonb)
returns integer language plpgsql security definer set search_path='' as $$
declare
  actor uuid := auth.uid();
  item record;
  new_id uuid;
  photo text;
  row_no int := 1;
  n int;
  digest text;
  previous private.passy_listing_imports;
begin
  if not coalesce(public.has_permission('data.import'),false) then
    raise exception 'Tài khoản chưa được cấp quyền nhập dữ liệu' using errcode='42501';
  end if;
  if batch is null or jsonb_typeof(listings) is distinct from 'array' then
    raise exception 'Lô nhập không hợp lệ';
  end if;
  n := jsonb_array_length(listings);
  if n not between 1 and 50 then raise exception 'Mỗi lô nhận từ 1 đến 50 tin'; end if;
  digest := md5(listings::text);
  insert into private.passy_listing_imports values(actor,batch,digest,n) on conflict do nothing;
  if not found then
    select * into strict previous from private.passy_listing_imports where actor_id=actor and batch_id=batch;
    if previous.payload_hash <> digest then raise exception 'Mã lô đã được dùng cho dữ liệu khác'; end if;
    return previous.listing_count;
  end if;

  for item in select * from jsonb_to_recordset(listings) as x(
    title text, description text, price bigint, category text, area text, photos text[], pickup_lat numeric, pickup_lng numeric, original_lat double precision, original_lng double precision, exact_pin boolean
  ) loop
    row_no := row_no + 1;
    if coalesce(length(trim(item.title)),0) not between 4 and 160
       or coalesce(length(trim(item.description)),0) not between 10 and 4000
       or coalesce(item.price,-1) not between 0 and 100000000000
       or not coalesce(item.category in ('Nội thất','Điện tử','Gia dụng','Sách','Thời trang','Đồ em bé','Thể thao','Khác'), false)
       or coalesce(length(trim(item.area)),0) not between 1 and 100
       or coalesce(cardinality(item.photos),0) not between 1 and 10 then
      raise exception 'Dòng % có thông tin chưa hợp lệ', row_no;
    end if;
    foreach photo in array item.photos loop
      if photo is null or photo !~ ('^'||actor::text||'/[0-9]+-[0-9]+[.](jpg|png|webp)$')
        or not exists(select 1 from storage.objects o where o.bucket_id='listing-images' and o.name=photo) then
        raise exception 'Ảnh dòng % chưa được tải vào Passy', row_no;
      end if;
    end loop;
    insert into public.listings(owner_id,title,description,price,category,area,image_path,additional_image_paths,pickup_lat,pickup_lng)
      values(actor,trim(item.title),trim(item.description),item.price,item.category,trim(item.area),
        item.photos[1],item.photos[2:10],item.pickup_lat,item.pickup_lng) returning id into new_id;
    if item.original_lat is not null or item.original_lng is not null then
      perform public.stage_set_place(new_id,item.original_lat,item.original_lng,coalesce(item.exact_pin,false));
    end if;
  end loop;
  insert into public.moderation_log(actor_id,action) values(actor,concat('Đăng hàng loạt · ',n,' tin · ',batch));
  return n;
end;
$$;
notify pgrst,'reload schema';
