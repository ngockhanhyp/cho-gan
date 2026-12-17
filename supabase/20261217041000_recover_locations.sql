-- One-time estimates. Never use these as original meeting points or expose saved addresses.
create table private.recovered_map_pins (
 listing uuid primary key references public.listings(id) on delete cascade,
 seller uuid not null references public.profiles(id) on delete cascade,
 area text not null, base_lat numeric not null, base_lng numeric not null,
 pin_lat float8 not null check(pin_lat between -90 and 90),
 pin_lng float8 not null check(pin_lng between -180 and 180),
 source text not null check(source in ('matched_estimate','cell_estimate','area_estimate')),
 recovered_at timestamptz not null default now()
);
alter table private.recovered_map_pins enable row level security;
revoke all on private.recovered_map_pins from public,anon,authenticated;

-- Public reference points, derived from LyondVa/vietnam-geojson-data (gis.vn),
-- ha-noi and bac-ninh phuong-xa-34: interior centroid of ward intersected
-- with the rounding cell, or ward centroid if no earlier pin exists.
with reference(area,old_lat,old_lng,lat,lng) as (values
('Cầu Giấy',21.02,105.79,21.023207,105.787518),
('Cầu Giấy',21.03,105.79,21.030083,105.789927),
('Cầu Giấy',21.04,105.78,21.038291,105.782857),
('Cầu Giấy',null,null,21.030912,105.788060),
('Hà Đông',20.97,105.78,20.970000,105.780000),
('Kim Liên',21.01,105.83,21.008834,105.830158),
('Láng',21.02,105.81,21.019304,105.808387),
('Nghĩa Đô',21.03,105.8,21.033347,105.801033),
('Phúc Thịnh',21.18,105.82,21.179866,105.820089),
('Phường Phù Khê · Tỉnh Bắc Ninh',21.15,105.93,21.150029,105.930036),
('Phường Võ Cường · Tỉnh Bắc Ninh',21.17,106.06,21.169344,106.060029),
('Từ Liêm',21.02,105.78,21.019089,105.778145),
('Xã Tam Đa · Tỉnh Bắc Ninh',21.19,106.01,21.189918,106.010153),
('Xã Tam Đa · Tỉnh Bắc Ninh',21.21,106.01,21.209750,106.010159),
('Xã Yên Phong · Tỉnh Bắc Ninh',21.19,105.96,21.190000,105.960000),
('Xã Yên Phong · Tỉnh Bắc Ninh',21.19,105.99,21.190000,105.990000),
('Xã Yên Phong · Tỉnh Bắc Ninh',21.19,106.0,21.190050,105.999869),
('Xã Yên Phong · Tỉnh Bắc Ninh',21.2,105.98,21.199930,105.979840),
('Xã Yên Phong · Tỉnh Bắc Ninh',21.2,105.99,21.197571,105.989792),
('Xã Yên Phong · Tỉnh Bắc Ninh',21.21,105.98,21.209719,105.978372),
('Xã Yên Phong · Tỉnh Bắc Ninh',null,null,21.195856,105.968087),
('Xã Yên Trung · Tỉnh Bắc Ninh',21.21,105.99,21.210000,105.990000),
('Xã Yên Trung · Tỉnh Bắc Ninh',21.21,106.0,21.210107,105.999307),
('Xã Yên Trung · Tỉnh Bắc Ninh',21.24,105.99,21.240145,105.992852),
('Yên Hòa',21.02,105.79,21.019182,105.790633),
('Yên Hòa',21.02,105.8,21.019027,105.798458)
), candidates as (
 select l.id,l.owner_id,l.area,l.pickup_lat,l.pickup_lng,r.lat,r.lng
 from public.listings l join reference r on r.area=l.area
  and r.old_lat is not distinct from l.pickup_lat and r.old_lng is not distinct from l.pickup_lng
 where l.status='available' and not l.moderated
  and not exists(select from private.stage_map_places p where p.listing=l.id)
 for update of l
)
insert into private.recovered_map_pins(listing,seller,area,base_lat,base_lng,pin_lat,pin_lng,source)
 select id,owner_id,area,coalesce(pickup_lat,round(lat,2)),coalesce(pickup_lng,round(lng,2)),lat,lng,
   case when pickup_lat is null then 'area_estimate' else 'cell_estimate' end
 from candidates;

-- Only fill blank compatibility fields. Pre-existing grid values are never changed.
update public.listings l set pickup_lat=r.base_lat,pickup_lng=r.base_lng
 from private.recovered_map_pins r where l.id=r.listing and r.source='area_estimate'
 and l.pickup_lat is null and l.pickup_lng is null;
create or replace function public.stage_map_pins(ids uuid[])
returns table(id uuid,lat float8,lng float8,kind text)
language sql stable security definer set search_path='' as $$
  with source as (
    select l.id,l.owner_id,coalesce(p.lat,r.pin_lat,l.pickup_lat::float8) as x,
      coalesce(p.lng,r.pin_lng,l.pickup_lng::float8) as y,
      case when p.exact then 'public' when p.listing is null then coalesce(r.source,'legacy') else 'near' end as kind
    from public.listings l left join private.stage_map_places p on p.listing=l.id and p.seller=l.owner_id
      and p.base_lat=l.pickup_lat and p.base_lng=l.pickup_lng
    left join private.recovered_map_pins r on r.listing=l.id and r.seller=l.owner_id and r.area=l.area
      and r.base_lat=l.pickup_lat and r.base_lng=l.pickup_lng
    where l.id=any(ids) and l.status='available' and not l.moderated and l.pickup_lat is not null
  ), seeds as (
    select s.*,decode(md5(k.secret::text||':'||s.owner_id::text||':'||round(x::numeric,5)||':'||round(y::numeric,5)), 'hex') as h
    from source s cross join private.stage_map_key k
  ), offsets as (
    select *, 2*pi()*(get_byte(h,0)*256+get_byte(h,1))/65536 as angle,
      case when kind not in ('legacy','near') then 0 else 150+100.0*get_byte(h,2)/255 end as meters from seeds
  )
  select id,x+meters*cos(angle)/111320,y+meters*sin(angle)/(111320*greatest(0.01,cos(radians(x)))),case when kind in ('area_estimate','cell_estimate','matched_estimate') then 'legacy' else kind end from offsets;
$$;

-- Remove the estimate on an explicit location change. Keep the new owner-selected
-- point authoritative even when it falls in the same rounded cell.
create function private.clear_recovered_map_pin() returns trigger language plpgsql
 security definer set search_path='' as $$
begin
 delete from private.recovered_map_pins where listing=coalesce((to_jsonb(new)->>'listing')::uuid,(to_jsonb(new)->>'id')::uuid);
 return new;
end $$;
create trigger clear_recovered_map_pin after insert or update on private.stage_map_places
 for each row execute function private.clear_recovered_map_pin();
create trigger invalidate_recovered_map_pin after update of pickup_lat,pickup_lng,area,owner_id on public.listings
 for each row when ((old.pickup_lat,old.pickup_lng,old.area,old.owner_id)
 is distinct from (new.pickup_lat,new.pickup_lng,new.area,new.owner_id))
 execute function private.clear_recovered_map_pin();
