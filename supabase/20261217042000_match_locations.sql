-- Only aggregated eligibility is reviewed. Persist the masked result, never the account point.
with places as (
 select distinct u.id, a->>'area' area, (a->>'lat')::numeric x,(a->>'lng')::numeric y
 from auth.users u cross join lateral (
   select item->'place' a from jsonb_array_elements(case when jsonb_typeof(raw_user_meta_data->'passy_places')='array'
    then raw_user_meta_data->'passy_places' else '[]' end) item
   union all select raw_user_meta_data->'passy_place_home' where not (raw_user_meta_data ? 'passy_places')
   union all select raw_user_meta_data->'passy_place_work' where not (raw_user_meta_data ? 'passy_places')
 ) q where jsonb_typeof(a->'lat')='number' and jsonb_typeof(a->'lng')='number'
), matched as (
 select r.listing,r.seller,min(p.x) as x,min(p.y) as y
 from private.recovered_map_pins r join places p on p.id=r.seller
   and round(p.x,2)=r.base_lat and round(p.y,2)=r.base_lng
 join public.listings l on l.id=r.listing and l.status='available' and not l.moderated
   and l.owner_id=r.seller and l.area=r.area and l.pickup_lat=r.base_lat and l.pickup_lng=r.base_lng
 where r.source='cell_estimate' and not exists(select from private.stage_map_places s where s.listing=r.listing)
 group by r.listing,r.seller,r.area having count(*)=1 and min(p.area)=r.area
), seeds as (
 select m.*,decode(md5(k.secret::text||':'||m.seller::text||':'||round(x::float8::numeric,5)||':'||round(y::float8::numeric,5)),'hex') h
 from matched m cross join private.stage_map_key k
), offsets as (
 select *,2*pi()*(get_byte(h,0)*256+get_byte(h,1))/65536 as angle,
  150+100.0*get_byte(h,2)/255 as meters from seeds
)
update private.recovered_map_pins r set source='matched_estimate',
 pin_lat=o.x+o.meters*cos(o.angle)/111320,
 pin_lng=o.y+o.meters*sin(o.angle)/(111320*greatest(0.01,cos(radians(o.x))))
 from offsets o where o.listing=r.listing and r.source='cell_estimate';
