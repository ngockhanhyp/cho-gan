-- Chỉ cho passy-staging (bản thử). Trong giai đoạn thử nghiệm, mỗi tin chỉ có một vị trí cố định:
-- tin cũ chưa có điểm riêng và điểm đã lưu theo mặc định cũ đều hiện đúng chỗ, không lệch 150–250 m.
-- Người bán tự tắt "Hiển thị vị trí chính xác" từ nay vẫn được làm mờ (exact = false).
-- Không chạy trên database thật nếu chưa có quyết định riêng: đổi điểm của người dùng thật sang chính xác.
update private.stage_map_places set exact = true where not exact;

create or replace function public.stage_map_pins(ids uuid[])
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
      case when kind in ('public','legacy') then 0 else 150+100.0*get_byte(h,2)/255 end as meters from seeds
  )
  select id,x+meters*cos(angle)/111320,y+meters*sin(angle)/(111320*greatest(0.01,cos(radians(x)))),kind from offsets;
$$;
