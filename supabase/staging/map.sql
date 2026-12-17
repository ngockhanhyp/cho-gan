-- Staging sidecar. No triggers or changes to production tables or policies.
create table private.stage_map_key (singleton boolean primary key check(singleton), secret uuid not null);
insert into private.stage_map_key values(true,gen_random_uuid());
create table private.stage_map_places (
  listing uuid primary key references public.listings(id) on delete cascade,
  seller uuid not null references public.profiles(id) on delete cascade,
  lat double precision not null check(lat between -90 and 90),
  lng double precision not null check(lng between -180 and 180),
  exact boolean not null,
  base_lat numeric not null, base_lng numeric not null
);
alter table private.stage_map_key enable row level security;
alter table private.stage_map_places enable row level security;
revoke all on private.stage_map_key,private.stage_map_places from public,anon,authenticated;

create function public.stage_set_place(target uuid, latitude double precision, longitude double precision, is_public boolean)
returns void language plpgsql security definer set search_path='' as $$
declare item public.listings;
begin
  select * into item from public.listings where id=target and owner_id=auth.uid()
    and status<>'hidden' and not moderated for update;
  if not found or item.pickup_lat is null or abs(item.pickup_lat-latitude)>0.00500001
      or abs(item.pickup_lng-longitude)>0.00500001 then
    raise exception 'Invalid listing or location';
  end if;
  insert into private.stage_map_places values(target,item.owner_id,latitude,longitude,is_public,item.pickup_lat,item.pickup_lng)
  on conflict(listing) do update set seller=excluded.seller,lat=excluded.lat,lng=excluded.lng,
    exact=excluded.exact,base_lat=excluded.base_lat,base_lng=excluded.base_lng;
end $$;

create function public.stage_my_place(target uuid)
returns table(lat float8,lng float8,exact boolean)
language sql stable security definer set search_path='' as $$
  select p.lat,p.lng,p.exact from private.stage_map_places p join public.listings l on l.id=p.listing
  where p.listing=target and p.seller=auth.uid() and l.owner_id=p.seller and l.status<>'hidden'
    and l.pickup_lat=p.base_lat and l.pickup_lng=p.base_lng;
$$;

-- Stable offset per seller and address. Historical rows only have a grid point.
create function public.stage_map_pins(ids uuid[])
returns table(id uuid,lat float8,lng float8,kind text)
language sql stable security definer set search_path='' as $$
  with source as (
    select l.id,l.owner_id,coalesce(p.lat,l.pickup_lat::float8) as x,
      coalesce(p.lng,l.pickup_lng::float8) as y,
      case when p.exact then 'public' when p.listing is null then 'legacy' else 'near' end as kind
    from public.listings l left join private.stage_map_places p on p.listing=l.id and p.seller=l.owner_id
      and p.base_lat=l.pickup_lat and p.base_lng=l.pickup_lng
    where l.id=any(ids) and l.status='available' and not l.moderated and l.pickup_lat is not null
  ), seeds as (
    select s.*,decode(md5(k.secret::text||':'||s.owner_id::text||':'||round(x::numeric,5)||':'||round(y::numeric,5)), 'hex') as h
    from source s cross join private.stage_map_key k
  ), offsets as (
    select *, 2*pi()*(get_byte(h,0)*256+get_byte(h,1))/65536 as angle,
      case when kind='public' then 0 else 150+100.0*get_byte(h,2)/255 end as meters from seeds
  )
  select id,x+meters*cos(angle)/111320,y+meters*sin(angle)/(111320*greatest(0.01,cos(radians(x)))),kind from offsets;
$$;
revoke all on function public.stage_set_place(uuid,float8,float8,boolean),public.stage_my_place(uuid),public.stage_map_pins(uuid[]) from public,anon,authenticated;
grant execute on function public.stage_set_place(uuid,float8,float8,boolean),public.stage_my_place(uuid) to authenticated;
grant execute on function public.stage_map_pins(uuid[]) to anon,authenticated;
