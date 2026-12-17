-- Preserve six-decimal registered coordinates privately for listings whose
-- old grid cell and area have one unambiguous match. Public pins stay as-is.
create table private.restored_registered_locations (
  listing uuid primary key references public.listings(id) on delete cascade,
  seller uuid not null references public.profiles(id) on delete cascade,
  old_lat numeric not null,
  old_lng numeric not null,
  restored_lat numeric(9,6) not null,
  restored_lng numeric(9,6) not null,
  restored_at timestamptz not null default now()
);
alter table private.restored_registered_locations enable row level security;
revoke all on private.restored_registered_locations from public,anon,authenticated;

with places as (
  select distinct u.id, a->>'area' area, (a->>'lat')::numeric x, (a->>'lng')::numeric y
  from auth.users u
  cross join lateral (
    select item->'place' a
    from jsonb_array_elements(case
      when jsonb_typeof(raw_user_meta_data->'passy_places')='array'
      then raw_user_meta_data->'passy_places' else '[]'::jsonb end) item
    union all
    select raw_user_meta_data->'passy_place_home'
    where not (raw_user_meta_data ? 'passy_places')
    union all
    select raw_user_meta_data->'passy_place_work'
    where not (raw_user_meta_data ? 'passy_places')
  ) q
  where jsonb_typeof(a->'lat')='number' and jsonb_typeof(a->'lng')='number'
), matched as (
  select r.listing, r.seller, r.base_lat, r.base_lng, min(p.x) x, min(p.y) y
  from private.recovered_map_pins r
  join places p on p.id=r.seller
    and round(p.x,2)=r.base_lat and round(p.y,2)=r.base_lng
  join public.listings l on l.id=r.listing and l.status='available' and not l.moderated
    and l.owner_id=r.seller and l.area=r.area
    and l.pickup_lat=r.base_lat and l.pickup_lng=r.base_lng
  where r.source='matched_estimate'
  group by r.listing,r.seller,r.base_lat,r.base_lng,r.area
  having count(*)=1 and bool_and(p.area=r.area)
)
insert into private.restored_registered_locations(listing,seller,old_lat,old_lng,restored_lat,restored_lng)
select listing,seller,base_lat,base_lng,round(x,6),round(y,6) from matched;
