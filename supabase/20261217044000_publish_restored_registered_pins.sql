-- The owner explicitly approved publishing recovered registered coordinates.
-- Only use rows captured by the unique account, grid-cell, and area match.
insert into private.stage_map_places(listing,seller,lat,lng,exact,base_lat,base_lng)
select r.listing,r.seller,r.restored_lat::float8,r.restored_lng::float8,true,
       l.pickup_lat,l.pickup_lng
from private.restored_registered_locations r
join public.listings l on l.id=r.listing and l.owner_id=r.seller
  and l.status='available' and not l.moderated
  and l.pickup_lat=r.old_lat and l.pickup_lng=r.old_lng
where round(r.restored_lat,2)=r.old_lat and round(r.restored_lng,2)=r.old_lng
on conflict(listing) do update set seller=excluded.seller,lat=excluded.lat,lng=excluded.lng,
  exact=true,base_lat=excluded.base_lat,base_lng=excluded.base_lng;
