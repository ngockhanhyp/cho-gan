-- Xếp hạng tin bằng công thức điểm, 22/12/2026. Chạy trên passy-staging trước.
--
-- Trang chủ (sắp xếp "Mặc định") không còn chỉ xếp theo tin mới nhất. Mỗi tin có một điểm
-- tính bằng "giờ": điểm = số giờ tính từ mốc 1970 của lúc đăng + số giờ cộng/trừ. Tin có
-- 5 ảnh được cộng 16 giờ, nghĩa là đứng ngang một tin ít ảnh đăng sau nó 16 giờ. Vì vậy
-- điểm không đổi theo thời gian (tin cũ tự trôi xuống khi có tin mới), lưu sẵn được vào cột
-- listings.rank_score và có chỉ mục, mỗi lượt tải trang không phải tính lại.
--
-- Cộng/trừ (giờ), sửa trong bảng private.ranking_weights rồi chạy
-- select private.refresh_listing_ranks(); là áp dụng ngay:
--   ảnh: +4 mỗi ảnh thêm (tối đa 4 ảnh thêm), không ảnh -48
--   mô tả từ 40 ký tự +6, có video +4, mỗi lượt lưu +2 (tối đa +10)
--   người bán hay trả lời: từ -24 đến +24 theo tỉ lệ trả lời trong 24 giờ (90 ngày gần nhất,
--     cần ít nhất 3 cuộc trò chuyện, chưa đủ thì không cộng không trừ)
--   mỗi người báo cáo chưa xử lý -24; đang giữ chỗ -72; đã bán -2160 (90 ngày); đã ẩn -4320
--   gần người xem (ô lưới khoảng 1 km): trong 2 km +48, 5 km +36, 10 km +24, 30 km +8
--   tìm kiếm: khớp đúng từ khóa (không dấu) +8760, đúng nguyên từ +48, tiêu đề bắt đầu
--     bằng từ khóa +24, giống từ khóa (sai chính tả) tới +72
-- Tỉ lệ trả lời và lượt lưu được cập nhật mỗi giờ (pg_cron), báo cáo cập nhật ngay.
-- "Mới nhất", "Giá thấp trước", "Giá cao trước" giữ như cũ.

-- 1. Trọng số --------------------------------------------------------------
create table if not exists private.ranking_weights (
  key text primary key,
  value numeric not null,
  note text not null
);
alter table private.ranking_weights enable row level security;
revoke all on private.ranking_weights from public, anon, authenticated;

insert into private.ranking_weights(key, value, note) values
  ('photo_extra',            4,    'giờ cộng cho mỗi ảnh sau ảnh đầu'),
  ('photo_extra_max',        4,    'số ảnh thêm tối đa được cộng'),
  ('photo_none',           -48,    'giờ cộng khi tin không có ảnh'),
  ('description',            6,    'giờ cộng khi mô tả từ description_min_chars ký tự'),
  ('description_min_chars', 40,    'số ký tự mô tả để được cộng'),
  ('video',                  4,    'giờ cộng khi có video'),
  ('save_each',              2,    'giờ cộng mỗi lượt lưu tin'),
  ('save_max',              10,    'giờ cộng tối đa từ lượt lưu'),
  ('seller_reply',          24,    'giờ cộng khi người bán trả lời mọi cuộc trò chuyện trong 24 giờ; trả lời một nửa thì 0, không trả lời thì trừ chừng đó'),
  ('seller_reply_min',       3,    'số cuộc trò chuyện tối thiểu để tính tỉ lệ trả lời'),
  ('report_each',          -24,    'giờ cộng cho mỗi người báo cáo chưa xử lý'),
  ('status_reserved',      -72,    'giờ cộng khi tin đang giữ chỗ'),
  ('status_sold',        -2160,    'giờ cộng khi tin đã bán'),
  ('status_hidden',      -4320,    'giờ cộng khi tin đã ẩn hoặc bị kiểm duyệt'),
  ('near_2km',              48,    'giờ cộng khi tin cách người xem tới 2 km'),
  ('near_5km',              36,    'giờ cộng khi tin cách người xem tới 5 km'),
  ('near_10km',             24,    'giờ cộng khi tin cách người xem tới 10 km'),
  ('near_30km',              8,    'giờ cộng khi tin cách người xem tới 30 km'),
  ('search_exact',        8760,    'giờ cộng khi tiêu đề chứa đúng từ khóa (không dấu)'),
  ('search_similar',        72,    'giờ cộng nhân với độ giống từ khóa (0 đến 1)'),
  ('search_word',           48,    'giờ cộng khi từ khóa là nguyên từ trong tiêu đề (bàn, không phải bánh)'),
  ('search_prefix',         24,    'giờ cộng khi tiêu đề bắt đầu bằng từ khóa')
on conflict (key) do nothing;

-- Weights as one object. Readable by the app (the feed needs the distance and
-- search weights); they are not secret.
create or replace function public.passy_rank_weights()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_object_agg(key, value), '{}'::jsonb) from private.ranking_weights
$$;
revoke all on function public.passy_rank_weights() from public;
grant execute on function public.passy_rank_weights() to anon, authenticated;

-- 2. Seller reply rate, refreshed hourly ------------------------------------
create table if not exists private.seller_rank_signals (
  seller_id uuid primary key,
  conversations integer not null,
  replied integer not null,
  updated_at timestamptz not null default now()
);
alter table private.seller_rank_signals enable row level security;
revoke all on private.seller_rank_signals from public, anon, authenticated;

-- 3. The score ---------------------------------------------------------------
alter table public.listings add column if not exists rank_score numeric not null default 0;

create or replace function private.listing_rank(l public.listings, w jsonb)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select round((
    extract(epoch from l.created_at) / 3600
    -- photos
    + case
        when l.image_path is null and coalesce(cardinality(l.additional_image_paths), 0) = 0
          then (w->>'photo_none')::numeric
        else least(
          (l.image_path is not null)::int + coalesce(cardinality(l.additional_image_paths), 0) - 1,
          (w->>'photo_extra_max')::numeric) * (w->>'photo_extra')::numeric
      end
    + case when char_length(btrim(coalesce(l.description, ''))) >= (w->>'description_min_chars')::numeric
        then (w->>'description')::numeric else 0 end
    + case when l.video_path is not null then (w->>'video')::numeric else 0 end
    -- saves
    + least((select count(*) from public.favorites f where f.listing_id = l.id) * (w->>'save_each')::numeric,
            (w->>'save_max')::numeric)
    -- seller reply rate: 100% -> +seller_reply, 50% -> 0, 0% -> -seller_reply
    + coalesce((select ((s.replied::numeric / s.conversations) - 0.5) * 2 * (w->>'seller_reply')::numeric
                from private.seller_rank_signals s
                where s.seller_id = l.owner_id and s.conversations >= (w->>'seller_reply_min')::numeric), 0)
    -- open reports
    + (select count(distinct r.reporter_id) from public.reports r
        where r.listing_id = l.id and r.message_id is null and not r.resolved
          and r.reporter_id is distinct from l.owner_id) * (w->>'report_each')::numeric
    + case
        when l.moderated or l.status = 'hidden' then (w->>'status_hidden')::numeric
        when l.status = 'sold' then (w->>'status_sold')::numeric
        when l.status = 'reserved' then (w->>'status_reserved')::numeric
        else 0
      end
  )::numeric, 2)
$$;
revoke all on function private.listing_rank(public.listings, jsonb) from public, anon, authenticated;

-- Every insert and update recomputes the score, so a client cannot set it.
create or replace function private.set_listing_rank()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.rank_score := private.listing_rank(new, public.passy_rank_weights());
  return new;
end;
$$;
revoke all on function private.set_listing_rank() from public, anon, authenticated;

drop trigger if exists set_listing_rank on public.listings;
create trigger set_listing_rank before insert or update on public.listings
  for each row execute function private.set_listing_rank();

-- Recompute seller reply rates, then rewrite only the scores that changed.
create or replace function private.refresh_listing_ranks()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  changed integer;
begin
  with firsts as (
    select c.id, c.seller_id, min(m.created_at) as asked_at
    from public.conversations c
    join public.messages m on m.conversation_id = c.id and m.sender_id = c.buyer_id
    where c.created_at > now() - interval '90 days' and c.buyer_id <> c.seller_id
    group by c.id, c.seller_id
  ), answered as (
    select f.seller_id, f.asked_at,
      exists (select 1 from public.messages m
              where m.conversation_id = f.id and m.sender_id = f.seller_id
                and m.created_at >= f.asked_at and m.created_at <= f.asked_at + interval '24 hours') as replied
    from firsts f
    -- A question asked in the last 24 hours may still get its answer.
    where f.asked_at < now() - interval '24 hours'
       or exists (select 1 from public.messages m
                  where m.conversation_id = f.id and m.sender_id = f.seller_id and m.created_at >= f.asked_at)
  ), counts as (
    select seller_id, count(*)::int as conversations, count(*) filter (where replied)::int as replied
    from answered group by seller_id
  )
  merge into private.seller_rank_signals s
  using counts c on s.seller_id = c.seller_id
  when matched then update set conversations = c.conversations, replied = c.replied, updated_at = now()
  when not matched then insert (seller_id, conversations, replied) values (c.seller_id, c.conversations, c.replied);

  -- Sellers with nothing to count any more go back to neutral.
  delete from private.seller_rank_signals s where s.updated_at < now();

  update public.listings l set rank_score = private.listing_rank(l, w.value)
  from (select public.passy_rank_weights() as value) w
  where l.rank_score is distinct from private.listing_rank(l, w.value);
  get diagnostics changed = row_count;
  return changed;
end;
$$;
revoke all on function private.refresh_listing_ranks() from public, anon, authenticated;

-- A new or resolved report changes the listing's score at once.
create or replace function private.rerank_reported_listing()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.listing_id is not null and new.message_id is null then
    update public.listings l set rank_score = private.listing_rank(l, public.passy_rank_weights())
    where l.id = new.listing_id;
  end if;
  return null;
end;
$$;
revoke all on function private.rerank_reported_listing() from public, anon, authenticated;

drop trigger if exists rerank_reported on public.reports;
create trigger rerank_reported after insert or update of resolved on public.reports
  for each row execute function private.rerank_reported_listing();

create index if not exists listings_rank_keyset on public.listings (rank_score desc, id desc);

do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'passy-listing-ranks';
  perform cron.schedule('passy-listing-ranks', '7 * * * *', 'select private.refresh_listing_ranks()');
end $$;

select private.refresh_listing_ranks();

-- 4. The feed ----------------------------------------------------------------
-- Default sort ('' or 'relevance') now orders by _score = rank_score + distance
-- bonus (when near_lat/near_lng are given) + search bonus (with a term). Pages
-- continue with the last row's _score and id. 'newest', 'low', 'high' as before.
-- Distance uses the pickup point rounded to a ~1 km grid, so ordering reveals no
-- more than the map's own approximate pins.
drop function if exists public.market_feed(text[], text, text, text, timestamptz, uuid, integer, text, bigint, numeric);
create or replace function public.market_feed(
  areas text[] default null,
  term text default '',
  kind text default '',
  sale_mode text default '',
  before_at timestamptz default null,
  before_id uuid default null,
  page_size integer default 60,
  sort text default '',
  before_price bigint default null,
  before_score numeric default null,
  near_lat double precision default null,
  near_lng double precision default null
)
returns setof jsonb
language sql
stable
set search_path = ''
as $$
  with q as (
    select n.raw,
           replace(replace(replace(n.raw, '\', '\\'), '%', '\%'), '_', '\_') as pattern,
           coalesce(sort, '') in ('', 'relevance') as ranked,
           char_length(n.raw) >= 4 as fuzzy,
           near_lat between -90 and 90 and near_lng between -180 and 180 as located,
           public.passy_rank_weights() as w
    from (select public.passy_fold(btrim(coalesce(term, ''))) as raw) n
  ), page as (
    select l.id, l.owner_id, l.title, l.price, l.category, l.area, l.image_path,
           l.status, l.created_at, l.pickup_lat, l.pickup_lng, l.handled_by_passy,
           l.rank_score, s.score as _score
    from public.listings l
    cross join q
    cross join lateral (
      select case when q.raw = '' then 0 else
               case when public.passy_fold(l.title) like '%' || q.pattern || '%' then 1 else 0 end end as exact,
             case when q.raw = '' then 0 else
               extensions.word_similarity(q.raw, public.passy_fold(l.title))::numeric end as similar,
             case when q.raw = '' then 0 else
               case when ' ' || public.passy_fold(l.title) || ' ' like '% ' || q.pattern || ' %' then 1 else 0 end end as word,
             case when q.raw = '' then 0 else
               case when public.passy_fold(l.title) like q.pattern || '%' then 1 else 0 end end as prefix
    ) m
    cross join lateral (
      select case
        when not coalesce(q.located, false) or l.pickup_lat is null or l.pickup_lng is null then 0
        else (select case
                when k <= 2 then (q.w->>'near_2km')::numeric
                when k <= 5 then (q.w->>'near_5km')::numeric
                when k <= 10 then (q.w->>'near_10km')::numeric
                when k <= 30 then (q.w->>'near_30km')::numeric
                else 0 end
              from (select sqrt(power((round(l.pickup_lat, 2)::float8 - near_lat) * 110.574, 2)
                         + power((round(l.pickup_lng, 2)::float8 - near_lng) * 111.32
                                 * cos(radians(near_lat)), 2)) as k) dist)
      end as bonus
    ) d
    cross join lateral (
      select round((l.rank_score + d.bonus
        + m.exact * (q.w->>'search_exact')::numeric
        + m.similar * (q.w->>'search_similar')::numeric
        + m.word * coalesce((q.w->>'search_word')::numeric, 0)
        + m.prefix * coalesce((q.w->>'search_prefix')::numeric, 0))::numeric, 4) as score
    ) s
    where (areas is null or l.area = any(areas))
      and (coalesce(kind, '') = '' or l.category = kind)
      and (coalesce(sale_mode, '') = ''
           or ((l.price = 0 or l.category = 'Cho tặng') = (sale_mode = 'gift')))
      and (q.raw = '' or m.exact + m.similar >= 1 or (q.fuzzy and m.similar >= 0.65))
      and (before_id is null or case
        when coalesce(sort, '') = 'low' then (l.price, l.id) > (coalesce(before_price, 0), before_id)
        when coalesce(sort, '') = 'high' then (l.price, l.id) < (coalesce(before_price, 0), before_id)
        when q.ranked then (s.score, l.id) < (coalesce(before_score, 0), before_id)
        else (l.created_at, l.id) < (before_at, before_id)
      end)
    order by
      case when sort = 'low' then l.price end asc,
      case when sort = 'low' then l.id end asc,
      case when sort = 'high' then l.price end desc,
      case when sort = 'high' then l.id end desc,
      case when q.ranked then s.score end desc,
      case when q.ranked then l.id end desc,
      l.created_at desc, l.id desc
    limit least(greatest(coalesce(page_size, 60), 1), 100)
  )
  select to_jsonb(p) || jsonb_build_object('_stagePin', to_jsonb(pin))
  from page p
  cross join q
  left join public.stage_map_pins(array(select id from page)) pin on pin.id = p.id
  order by
    case when sort = 'low' then p.price end asc,
    case when sort = 'low' then p.id end asc,
    case when sort = 'high' then p.price end desc,
    case when sort = 'high' then p.id end desc,
    case when q.ranked then p._score end desc,
    case when q.ranked then p.id end desc,
    p.created_at desc, p.id desc
$$;

grant execute on function public.market_feed(text[], text, text, text, timestamptz, uuid, integer, text, bigint, numeric, double precision, double precision)
  to anon, authenticated;
