-- Server-side market feed, 19/12/2026.
-- One request returns a page of listings with their map pins, filtered by area,
-- category, gift/sale and an accent-insensitive title search ("ban go" finds
-- "Bàn gỗ"), replacing several 200-row queries plus a separate pin request.
-- Pages continue with the created_at/id of the last row (keyset pagination).

create extension if not exists pg_trgm with schema extensions;

-- Lower-case and remove Vietnamese tone marks. Immutable so it can be indexed.
create or replace function public.passy_fold(value text)
returns text
language sql
immutable
parallel safe
set search_path = ''
as $$
  select translate(lower(normalize(coalesce(value, ''), NFC)),
    'áàảãạắằẳẵặăấầẩẫậâéèẻẽẹếềểễệêíìỉĩịóòỏõọốồổỗộôớờởỡợơúùủũụứừửữựưýỳỷỹỵđ',
    'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd')
$$;

create index if not exists listings_title_fold
  on public.listings using gin (public.passy_fold(title) extensions.gin_trgm_ops);
create index if not exists listings_feed_keyset
  on public.listings (created_at desc, id desc);

create index if not exists listings_price_keyset
  on public.listings (price, id);

drop function if exists public.market_feed(text[], text, text, text, timestamptz, uuid, integer);
-- sort: '' or 'newest' (newest first), 'low' (cheapest first), 'high' (most
-- expensive first). Pass the last row's created_at, price and id to continue.
create or replace function public.market_feed(
  areas text[] default null,
  term text default '',
  kind text default '',
  sale_mode text default '',
  before_at timestamptz default null,
  before_id uuid default null,
  page_size integer default 60,
  sort text default '',
  before_price bigint default null
)
returns setof jsonb
language sql
stable
set search_path = ''
as $$
  with needle as (
    select replace(replace(replace(public.passy_fold(btrim(coalesce(term, ''))),
      '\', '\\'), '%', '\%'), '_', '\_') as value
  ), page as (
    select l.id, l.owner_id, l.title, l.price, l.category, l.area, l.image_path,
           l.status, l.created_at, l.pickup_lat, l.pickup_lng, l.handled_by_passy
    from public.listings l, needle n
    where (areas is null or l.area = any(areas))
      and (coalesce(kind, '') = '' or l.category = kind)
      and (coalesce(sale_mode, '') = ''
           or ((l.price = 0 or l.category = 'Cho tặng') = (sale_mode = 'gift')))
      and (n.value = '' or public.passy_fold(l.title) like '%' || n.value || '%')
      and (before_id is null or case coalesce(sort, '')
        when 'low' then (l.price, l.id) > (coalesce(before_price, 0), before_id)
        when 'high' then (l.price, l.id) < (coalesce(before_price, 0), before_id)
        else (l.created_at, l.id) < (before_at, before_id)
      end)
    order by
      case when sort = 'low' then l.price end asc,
      case when sort = 'low' then l.id end asc,
      case when sort = 'high' then l.price end desc,
      case when sort = 'high' then l.id end desc,
      l.created_at desc, l.id desc
    limit least(greatest(coalesce(page_size, 60), 1), 100)
  )
  select to_jsonb(p) || jsonb_build_object('_stagePin', to_jsonb(pin))
  from page p
  left join public.stage_map_pins(array(select id from page)) pin on pin.id = p.id
  order by
    case when sort = 'low' then p.price end asc,
    case when sort = 'low' then p.id end asc,
    case when sort = 'high' then p.price end desc,
    case when sort = 'high' then p.id end desc,
    p.created_at desc, p.id desc
$$;

grant execute on function public.passy_fold(text) to anon, authenticated;
grant execute on function public.market_feed(text[], text, text, text, timestamptz, uuid, integer, text, bigint)
  to anon, authenticated;

-- Nearby search: also bound longitude before the distance math, and match the
-- title the same accent-insensitive way as the feed.
create or replace function public.nearby_market_listings(lat double precision, lng double precision, km integer, term text default ''::text, kind text default ''::text, sale_mode text default ''::text)
returns setof jsonb
language sql
stable
set search_path to ''
as $function$
  with candidates as materialized (
    select l.* from public.listings l where km in (3,10,30)
      and lat between -90 and 90 and lng between -180 and 180
      and l.pickup_lat between lat-km/110.0-0.01 and lat+km/110.0+0.01
      and l.pickup_lng between lng-km/(111.32*greatest(0.01,cos(radians(lat))))-0.01
                           and lng+km/(111.32*greatest(0.01,cos(radians(lat))))+0.01
      and not l.moderated and l.status='available'
      and (kind='' or l.category=kind)
      and strpos(public.passy_fold(l.title),public.passy_fold(btrim(term)))>0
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
$function$;
