-- Báo cáo quản trị: danh sách chi tiết sau mỗi con số (bấm vào số để xem ai, tin nào, cuộc chat nào).
-- Cùng cách lọc với admin_growth_report: bỏ tài khoản nội bộ, tin thử, tin đã ẩn; tin của đội tùy p_include_team.
-- Chỉ người có quyền analytics.view. Email chỉ trả về khi người xem có thêm quyền members.view.
-- Không trả về nội dung tin nhắn, số điện thoại hay địa chỉ.
create or replace function public.admin_report_detail(
  p_metric text, p_from date, p_to date, p_include_team boolean default false,
  p_category text default null, p_province text default null,
  p_min_price bigint default null, p_max_price bigint default null)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  tz constant text := 'Asia/Ho_Chi_Minh';
  t0 timestamptz; t1 timestamptz;
  show_email boolean := public.has_permission('members.view');
  kind text;
  result_rows jsonb;
begin
  if not public.has_permission('analytics.view') then
    raise exception 'Không có quyền xem báo cáo quản trị' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 365 then
    raise exception 'Khoảng ngày không hợp lệ';
  end if;
  t0 := (p_from::timestamp) at time zone tz;
  t1 := ((p_to + 1)::timestamp) at time zone tz;
  kind := case
    when p_metric in ('new_accounts', 'active_users', 'new_sellers', 'first_time_sellers', 'buyers', 'repeat_sellers') then 'member'
    when p_metric in ('new_listings', 'listings_asked', 'stale', 'catalog', 'active_listings', 'sold_listings', 'listings_favorited')
      or p_metric like 'funnel_%' then 'listing'
    when p_metric in ('conversations', 'messages') then 'conversation'
    when p_metric in ('appointments', 'deals') then 'appointment'
    when p_metric = 'reviews' then 'review'
    when p_metric = 'reports' then 'report'
  end;
  if kind is null then raise exception 'Chỉ số không hợp lệ'; end if;

  with
  internal as (select distinct i.id from private.report_internal_accounts() i),
  people as (select p.* from public.profiles p where p.id not in (select id from internal)),
  lst0 as (select l.*,
      coalesce(nullif(l.category, ''), 'Khác') as cat,
      case when position('·' in l.area) > 0 then btrim(split_part(l.area, '·', 2))
           else coalesce(nullif(btrim(l.area), ''), 'Chưa rõ') end as province
    from private.report_listings(p_include_team) l),
  lst as (select * from lst0 l
    where (p_category is null or l.cat = p_category)
      and (p_province is null or l.province = p_province)
      and (p_min_price is null or l.price >= p_min_price)
      and (p_max_price is null or l.price <= p_max_price)),
  convs as (
    select c.* from public.conversations c join lst0 l on l.id = c.listing_id
    where c.buyer_id not in (select id from internal)),
  msgs as (select m.* from public.messages m join convs c on c.id = m.conversation_id),
  appts as (select a.*, c.listing_id, c.buyer_id, c.seller_id from public.appointments a join convs c on c.id = a.conversation_id),
  acts as (
    select owner_id as uid, created_at as at from lst0
    union all select buyer_id, created_at from convs
    union all select sender_id, created_at from msgs
    union all select proposer_id, created_at from appts
    union all select r.reviewer_id, r.created_at from public.reviews r
    union all select cp.author_id, cp.created_at from public.community_posts cp
    union all select cr.author_id, cr.created_at from public.community_replies cr),
  member_counts as (
    select x.uid, x.n from (
      select uid, count(*) n from acts where p_metric = 'active_users' and at >= t0 and at < t1 group by uid
      union all
      select owner_id, count(*) from lst0 where p_metric = 'new_sellers' and created_at >= t0 and created_at < t1 group by owner_id
      union all
      select owner_id, count(*) from lst0 where p_metric = 'first_time_sellers' group by owner_id
        having min(created_at) >= t0 and min(created_at) < t1
      union all
      select buyer_id, count(*) from convs where p_metric = 'buyers' and created_at >= t0 and created_at < t1 group by buyer_id
      union all
      select owner_id, count(*) from lst0 where p_metric = 'repeat_sellers' group by owner_id having count(*) >= 2
      union all
      select p.id, (select count(*) from lst0 l where l.owner_id = p.id) from people p
        where p_metric = 'new_accounts' and p.created_at >= t0 and p.created_at < t1
    ) x where x.uid not in (select id from internal)),
  listing_pick as (
    select l.id, null::bigint as n from lst l where
      (p_metric = 'new_listings' and l.created_at >= t0 and l.created_at < t1)
      or (p_metric like 'funnel_%' and l.created_at >= t0 and l.created_at < t1 and (
        p_metric = 'funnel_listed'
        or (p_metric = 'funnel_asked' and exists (select 1 from convs c where c.listing_id = l.id))
        or (p_metric = 'funnel_messaged' and exists (select 1 from msgs m join convs c on c.id = m.conversation_id
              where c.listing_id = l.id and m.sender_id = c.buyer_id))
        or (p_metric = 'funnel_appointment' and exists (select 1 from appts a where a.listing_id = l.id))
        or (p_metric = 'funnel_sold' and (l.status = 'sold' or exists (select 1 from appts a where a.listing_id = l.id and a.status = 'completed' and a.completed_at is not null)))
        or (p_metric = 'funnel_reviewed' and exists (select 1 from appts a join public.reviews r on r.appointment_id = a.id where a.listing_id = l.id))))
      or (p_metric = 'stale' and l.status = 'available' and l.created_at < now() - interval '7 days'
          and not exists (select 1 from convs c where c.listing_id = l.id))
      or p_metric = 'catalog'
      or (p_metric = 'active_listings' and l.status = 'available')
      or (p_metric = 'sold_listings' and l.status = 'sold')
    union all
    select c.listing_id, count(*) from convs c join lst l on l.id = c.listing_id
      where p_metric = 'listings_asked' and c.created_at >= t0 and c.created_at < t1 group by c.listing_id
    union all
    select f.listing_id, count(*) from public.favorites f join lst l on l.id = f.listing_id
      where p_metric = 'listings_favorited' and f.user_id not in (select id from internal) group by f.listing_id)
  select case kind
    when 'member' then (select coalesce(jsonb_agg(x order by x.n desc nulls last, x.created_at desc), '[]'::jsonb) from (
        select p.id, p.name, p.area, p.created_at, mc.n,
          case when show_email then u.email end as email
        from member_counts mc join people p on p.id = mc.uid join auth.users u on u.id = p.id
        order by mc.n desc nulls last, p.created_at desc limit 500) x)
    when 'listing' then (select coalesce(jsonb_agg(x order by x.n desc nulls last, x.created_at desc), '[]'::jsonb) from (
        select l.id, l.title, l.price, l.cat as category, l.province, l.status, l.created_at, l.image_path,
          o.name as owner_name, l.owner_id, lp.n,
          (select count(*) from convs c where c.listing_id = l.id) as asks
        from listing_pick lp join lst l on l.id = lp.id left join public.profiles o on o.id = l.owner_id
        order by lp.n desc nulls last, l.created_at desc limit 500) x)
    when 'conversation' then (select coalesce(jsonb_agg(x order by x.n desc, x.created_at desc), '[]'::jsonb) from (
        select c.id, c.listing_id, l.title as listing_title, l.price, c.created_at,
          c.buyer_id, b.name as buyer_name, c.seller_id, s.name as seller_name,
          (select count(*) from msgs m where m.conversation_id = c.id and m.created_at >= t0 and m.created_at < t1) as n
        from convs c join lst l on l.id = c.listing_id
          left join public.profiles b on b.id = c.buyer_id left join public.profiles s on s.id = c.seller_id
        where (p_metric = 'conversations' and c.created_at >= t0 and c.created_at < t1)
           or (p_metric = 'messages' and exists (select 1 from msgs m where m.conversation_id = c.id and m.created_at >= t0 and m.created_at < t1))
        order by c.created_at desc limit 500) x)
    when 'appointment' then (select coalesce(jsonb_agg(x order by x.at desc), '[]'::jsonb) from (
        select a.id, a.listing_id, l.title as listing_title, l.price, a.status, a.meet_at,
          coalesce(a.completed_at, a.created_at) as at,
          a.buyer_id, b.name as buyer_name, a.seller_id, s.name as seller_name
        from appts a join lst l on l.id = a.listing_id
          left join public.profiles b on b.id = a.buyer_id left join public.profiles s on s.id = a.seller_id
        where (p_metric = 'appointments' and a.created_at >= t0 and a.created_at < t1)
           or (p_metric = 'deals' and a.status = 'completed' and a.completed_at >= t0 and a.completed_at < t1)
        order by coalesce(a.completed_at, a.created_at) desc limit 500) x)
    when 'review' then (select coalesce(jsonb_agg(x order by x.created_at desc), '[]'::jsonb) from (
        select r.id, r.rating, r.body, r.created_at, r.reviewer_id, rv.name as reviewer_name,
          r.reviewee_id, re.name as reviewee_name
        from public.reviews r left join public.profiles rv on rv.id = r.reviewer_id
          left join public.profiles re on re.id = r.reviewee_id
        where r.created_at >= t0 and r.created_at < t1 and r.reviewer_id not in (select id from internal)
        order by r.created_at desc limit 500) x)
    when 'report' then (select coalesce(jsonb_agg(x order by x.created_at desc), '[]'::jsonb) from (
        select r.id, r.reason, r.resolved, r.created_at, r.listing_id, l.title as listing_title
        from public.reports r left join public.listings l on l.id = r.listing_id
        where r.created_at >= t0 and r.created_at < t1
        order by r.created_at desc limit 500) x)
  end into result_rows;

  return jsonb_build_object('kind', kind, 'metric', p_metric, 'from', p_from, 'to', p_to,
    'rows', coalesce(result_rows, '[]'::jsonb), 'emails', show_email);
end $$;

revoke all on function public.admin_report_detail(text, date, date, boolean, text, text, bigint, bigint) from public, anon;
grant execute on function public.admin_report_detail(text, date, date, boolean, text, text, bigint, bigint) to authenticated;
