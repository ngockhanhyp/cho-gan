-- Báo cáo quản trị: số liệu tăng trưởng cho đội Passy họp và quyết định hướng kinh doanh.
-- Chỉ người có quyền analytics.view (và Chủ sàn gốc) gọi được. Không trả về thông tin liên hệ.
-- Luôn loại: tài khoản nội bộ (Chủ sàn gốc, nhân sự đang có quyền, tài khoản đánh dấu tay),
-- tin thử (đánh dấu tay hoặc tiêu đề bắt đầu bằng test/demo/tin thử), tin đã ẩn hoặc bị gỡ.
-- Tin do tài khoản nội bộ đăng chỉ được tính khi người xem bật "gồm tin của đội".
-- Ngày tính theo giờ Việt Nam.

insert into private.staff_permissions(key, label) values ('analytics.view', 'Xem báo cáo quản trị')
on conflict (key) do nothing;
insert into private.staff_role_permissions(role_key, permission) values ('operations_admin', 'analytics.view')
on conflict do nothing;

create table if not exists private.report_exclusions (
  kind text not null check (kind in ('account', 'listing')),
  target uuid not null,
  reason text not null default '',
  added_by uuid references public.profiles(id) on delete set null,
  added_at timestamptz not null default now(),
  primary key (kind, target)
);
alter table private.report_exclusions enable row level security;

-- Tài khoản nội bộ và lý do.
create or replace function private.report_internal_accounts()
returns table(id uuid, why text)
language sql stable security definer set search_path = '' as $$
  select u.id, 'Quản trị gốc' from auth.users u join public.admin_emails a on lower(a.email) = lower(u.email)
  union
  select a.user_id, 'Nhân sự' from private.staff_assignments a
   where a.revoked_at is null and (a.expires_at is null or a.expires_at > now())
  union
  select g.user_id, 'Nhân sự' from private.staff_permission_grants g
   where g.revoked_at is null and (g.expires_at is null or g.expires_at > now())
  union
  select m.user_id, 'Nhân sự' from public.moderators m
  union
  select e.target, 'Đánh dấu tay' from private.report_exclusions e where e.kind = 'account';
$$;

create or replace function private.report_is_test_title(title text) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(title, '') ~* '^\s*(test|testing|demo|tin thử|thử nghiệm|đăng thử)([^[:alnum:]]|$)';
$$;

-- Tin đưa vào báo cáo: không phải tin thử, không bị ẩn/gỡ, không của tài khoản nội bộ (trừ khi gồm tin của đội).
create or replace function private.report_listings(include_team boolean)
returns setof public.listings
language sql stable security definer set search_path = '' as $$
  select l.* from public.listings l
  where l.status <> 'hidden' and not l.moderated
    and not private.report_is_test_title(l.title)
    and not exists (select 1 from private.report_exclusions e where e.kind = 'listing' and e.target = l.id)
    and not exists (select 1 from private.auto_hidden_listings h where h.listing_id = l.id)
    and (include_team or l.owner_id not in (select i.id from private.report_internal_accounts() i));
$$;

revoke all on function private.report_internal_accounts(), private.report_listings(boolean) from public, anon, authenticated;

create or replace function public.admin_growth_report(p_days integer default 7, p_include_team boolean default false)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  tz constant text := 'Asia/Ho_Chi_Minh';
  days integer := least(greatest(coalesce(p_days, 7), 7), 120);
  today date := (now() at time zone tz)::date;
  d0 date; p0 date;
  t0 timestamptz; tp timestamptz; t1 timestamptz;
  result jsonb;
begin
  if not public.has_permission('analytics.view') then
    raise exception 'Không có quyền xem báo cáo quản trị' using errcode = '42501';
  end if;
  d0 := today - days + 1;
  p0 := d0 - days;
  t0 := (d0::timestamp) at time zone tz;
  tp := (p0::timestamp) at time zone tz;
  t1 := ((today + 1)::timestamp) at time zone tz;

  with
  internal as (select distinct i.id from private.report_internal_accounts() i),
  people as (select p.* from public.profiles p where p.id not in (select id from internal)),
  lst as (select * from private.report_listings(p_include_team)),
  convs as (
    select c.*, l.created_at as listing_created_at, l.price, l.category, l.area
    from public.conversations c join lst l on l.id = c.listing_id
    where c.buyer_id not in (select id from internal)),
  msgs as (select m.* from public.messages m join convs c on c.id = m.conversation_id),
  appts as (select a.*, c.listing_id, c.price from public.appointments a join convs c on c.id = a.conversation_id),
  deals as (
    select a.listing_id, a.price, a.completed_at as at from appts a
    where a.status = 'completed' and a.completed_at is not null),
  -- Mọi hành động của người dùng thật, để đếm người hoạt động.
  acts as (
    select owner_id as uid, created_at as at from lst
    union all select buyer_id, created_at from convs
    union all select sender_id, created_at from msgs
    union all select proposer_id, created_at from appts
    union all select r.reviewer_id, r.created_at from public.reviews r
    union all select cp.author_id, cp.created_at from public.community_posts cp
    union all select cr.author_id, cr.created_at from public.community_replies cr),
  real_acts as (select a.uid, a.at, (a.at at time zone tz)::date as day from acts a where a.uid not in (select id from internal)),
  first_reply as (
    select c.id, c.created_at,
      (select min(m.created_at) from msgs m where m.conversation_id = c.id and m.sender_id = c.seller_id) as replied_at,
      (select min(m.created_at) from msgs m where m.conversation_id = c.id) as first_msg_at
    from convs c),
  first_ask as (
    select l.id, l.created_at, min(c.created_at) as asked_at
    from lst l left join convs c on c.listing_id = l.id group by l.id, l.created_at),
  province as (
    select l.id, case when position('·' in l.area) > 0 then btrim(split_part(l.area, '·', 2))
                      else coalesce(nullif(btrim(l.area), ''), 'Chưa rõ') end as name
    from lst l),
  period_block as (
    select jsonb_build_object(
      'new_accounts', (select count(*) from people where created_at >= s and created_at < e),
      'new_listings', (select count(*) from lst where created_at >= s and created_at < e),
      'new_sellers', (select count(distinct owner_id) from lst where created_at >= s and created_at < e),
      'first_time_sellers', (select count(*) from (select owner_id, min(created_at) f from lst group by owner_id) x where f >= s and f < e),
      'new_listing_value', (select coalesce(sum(price), 0) from lst where created_at >= s and created_at < e),
      'conversations', (select count(*) from convs where created_at >= s and created_at < e),
      'buyers', (select count(distinct buyer_id) from convs where created_at >= s and created_at < e),
      'listings_asked', (select count(distinct listing_id) from convs where created_at >= s and created_at < e),
      'messages', (select count(*) from msgs where created_at >= s and created_at < e),
      'appointments', (select count(*) from appts where created_at >= s and created_at < e),
      'deals', (select count(*) from deals where at >= s and at < e),
      'gmv', (select coalesce(sum(price), 0) from deals where at >= s and at < e),
      'reviews', (select count(*) from public.reviews r where r.created_at >= s and r.created_at < e
                    and r.reviewer_id not in (select id from internal)),
      'rating', (select round(avg(r.rating)::numeric, 2) from public.reviews r where r.created_at >= s and r.created_at < e
                    and r.reviewer_id not in (select id from internal)),
      'active_users', (select count(distinct uid) from real_acts where at >= s and at < e),
      'reports', (select count(*) from public.reports r where r.created_at >= s and r.created_at < e),
      'community_posts', (select count(*) from public.community_posts cp where cp.created_at >= s and cp.created_at < e
                    and cp.author_id not in (select id from internal)),
      'reply_rate', (select round(100.0 * count(*) filter (where replied_at is not null) / nullif(count(*), 0), 1)
                     from first_reply where created_at >= s and created_at < e),
      'reply_hours_median', (select round((percentile_cont(0.5) within group (order by extract(epoch from replied_at - first_msg_at)) / 3600)::numeric, 1)
                     from first_reply where created_at >= s and created_at < e and replied_at is not null and first_msg_at is not null),
      'first_ask_hours_median', (select round((percentile_cont(0.5) within group (order by extract(epoch from asked_at - created_at)) / 3600)::numeric, 1)
                     from first_ask where created_at >= s and created_at < e and asked_at is not null)
    ) as v, label
    from (values (t0, t1, 'current'), (tp, t0, 'previous')) as w(s, e, label)),
  daily as (
    select g.day,
      (select count(*) from people p where (p.created_at at time zone tz)::date = g.day) as accounts,
      (select count(*) from people p where (p.created_at at time zone tz)::date <= g.day) as accounts_total,
      (select count(*) from lst l where (l.created_at at time zone tz)::date = g.day) as listings,
      (select count(*) from lst l where (l.created_at at time zone tz)::date <= g.day) as listings_total,
      (select count(*) from convs c where (c.created_at at time zone tz)::date = g.day) as conversations,
      (select count(*) from msgs m where (m.created_at at time zone tz)::date = g.day) as messages,
      (select count(*) from deals d where (d.at at time zone tz)::date = g.day) as deals,
      (select count(distinct uid) from real_acts a where a.day = g.day) as active_users
    from (select gs::date as day from generate_series(d0::timestamp, today::timestamp, interval '1 day') gs) g),
  weeks as (
    select w.wk,
      (select count(*) from people p where date_trunc('week', p.created_at at time zone tz)::date = w.wk) as accounts,
      (select count(*) from lst l where date_trunc('week', l.created_at at time zone tz)::date = w.wk) as listings,
      (select count(*) from convs c where date_trunc('week', c.created_at at time zone tz)::date = w.wk) as conversations,
      (select count(*) from deals d where date_trunc('week', d.at at time zone tz)::date = w.wk) as deals,
      (select count(distinct uid) from real_acts a where date_trunc('week', a.day)::date = w.wk) as active_users
    from (select (date_trunc('week', today::timestamp)::date - 7 * k) as wk from generate_series(0, 11) k) w),
  cohorts as (
    select c.wk, c.size,
      (select jsonb_agg(round(100.0 * (
          select count(distinct a.uid) from real_acts a
          where a.uid in (select p.id from people p where date_trunc('week', p.created_at at time zone tz)::date = c.wk)
            and date_trunc('week', a.day)::date = c.wk + 7 * n) / nullif(c.size, 0), 0) order by n)
       from generate_series(0, ((date_trunc('week', today::timestamp)::date - c.wk) / 7)::int) n) as kept
    from (select date_trunc('week', p.created_at at time zone tz)::date as wk, count(*) as size
          from people p where p.created_at >= ((date_trunc('week', today::timestamp)::date - 56)::timestamp at time zone tz)
          group by 1) c),
  stickiness as (
    select (select round(avg(n), 1) from (select count(distinct uid) n from real_acts
              where day > today - 30 group by day) x) as dau_avg,
           (select count(distinct uid) from real_acts where day > today - 7) as wau,
           (select count(distinct uid) from real_acts where day > today - 30) as mau)
  select jsonb_build_object(
    'generated_at', now(),
    'days', days, 'from', d0, 'to', today, 'previous_from', p0, 'include_team', p_include_team,
    'current', (select v from period_block where label = 'current'),
    'previous', (select v from period_block where label = 'previous'),
    'totals', jsonb_build_object(
      'accounts', (select count(*) from people),
      'listings', (select count(*) from lst),
      'active_listings', (select count(*) from lst where status = 'available'),
      'reserved_listings', (select count(*) from lst where status = 'reserved'),
      'sold_listings', (select count(*) from lst where status = 'sold'),
      'sellers', (select count(distinct owner_id) from lst),
      'repeat_sellers', (select count(*) from (select owner_id from lst group by owner_id having count(*) >= 2) x),
      'favorites', (select count(*) from public.favorites f join lst l on l.id = f.listing_id
                     where f.user_id not in (select id from internal)),
      'listings_favorited', (select count(distinct f.listing_id) from public.favorites f join lst l on l.id = f.listing_id
                     where f.user_id not in (select id from internal)),
      'push_users', (select count(distinct s.user_id) from public.push_subscriptions s where s.user_id in (select id from people)),
      'signed_in_7d', (select count(*) from auth.users u join people p on p.id = u.id where u.last_sign_in_at >= now() - interval '7 days'),
      'signed_in_30d', (select count(*) from auth.users u join people p on p.id = u.id where u.last_sign_in_at >= now() - interval '30 days'),
      'communities', (select count(*) from public.communities),
      'blocks', (select count(*) from public.blocks),
      'suspended', (select count(*) from private.account_suspensions s where s.lifted_at is null),
      'reports_open', (select count(*) from public.reports r where not r.resolved),
      'auto_hidden', (select count(*) from private.auto_hidden_listings),
      'stale_listings', (select count(*) from lst l where l.status = 'available' and l.created_at < now() - interval '7 days'
                          and not exists (select 1 from convs c where c.listing_id = l.id)),
      'consignments', (select coalesce(jsonb_object_agg(status, n), '{}'::jsonb) from (
                          select status, count(*) n from public.consignment_requests group by status) x),
      'donations', (select coalesce(jsonb_object_agg(status, n), '{}'::jsonb) from (
                          select status, count(*) n from public.donation_requests group by status) x)),
    'stickiness', (select to_jsonb(s) from stickiness s),
    'quality', (select jsonb_build_object(
        'listings', count(*),
        'photos_avg', round(avg(1 + coalesce(cardinality(additional_image_paths), 0))::numeric, 1),
        'three_photos', count(*) filter (where 1 + coalesce(cardinality(additional_image_paths), 0) >= 3),
        'video', count(*) filter (where video_path is not null),
        'offers', count(*) filter (where accepts_offers),
        'pickup_point', count(*) filter (where pickup_lat is not null),
        'free', count(*) filter (where price = 0),
        'passy_handled', count(*) filter (where handled_by_passy),
        'price_median', percentile_cont(0.5) within group (order by price) filter (where price > 0))
      from lst where created_at >= t0 and created_at < t1),
    'funnel', (select jsonb_build_object(
        'listed', count(*),
        'asked', count(*) filter (where exists (select 1 from convs c where c.listing_id = l.id)),
        'messaged', count(*) filter (where exists (select 1 from msgs m join convs c on c.id = m.conversation_id where c.listing_id = l.id and m.sender_id = c.buyer_id)),
        'appointment', count(*) filter (where exists (select 1 from appts a where a.listing_id = l.id)),
        'sold', count(*) filter (where l.status = 'sold' or exists (select 1 from deals d where d.listing_id = l.id)),
        'reviewed', count(*) filter (where exists (select 1 from appts a join public.reviews r on r.appointment_id = a.id where a.listing_id = l.id)))
      from lst l where l.created_at >= t0 and l.created_at < t1),
    'daily', (select coalesce(jsonb_agg(to_jsonb(d) order by d.day), '[]'::jsonb) from daily d),
    'weekly', (select coalesce(jsonb_agg(to_jsonb(w) order by w.wk), '[]'::jsonb) from weeks w),
    'cohorts', (select coalesce(jsonb_agg(jsonb_build_object('week', wk, 'size', size, 'kept', kept) order by wk), '[]'::jsonb) from cohorts),
    'categories', (select coalesce(jsonb_agg(x order by x.listings desc), '[]'::jsonb) from (
        select coalesce(nullif(l.category, ''), 'Khác') as name, count(*) as listings,
          count(*) filter (where l.created_at >= t0) as new_listings,
          count(*) filter (where exists (select 1 from convs c where c.listing_id = l.id)) as asked,
          count(*) filter (where l.status = 'sold') as sold,
          percentile_cont(0.5) within group (order by l.price) filter (where l.price > 0) as price_median
        from lst l group by 1) x),
    'provinces', (select coalesce(jsonb_agg(x order by x.listings desc), '[]'::jsonb) from (
        select pv.name, count(*) as listings,
          count(*) filter (where l.created_at >= t0) as new_listings,
          count(distinct l.owner_id) as sellers,
          count(*) filter (where exists (select 1 from convs c where c.listing_id = l.id)) as asked,
          count(*) filter (where l.status = 'sold') as sold
        from lst l join province pv on pv.id = l.id group by 1 order by 2 desc limit 15) x),
    'prices', (select coalesce(jsonb_agg(x order by x.ord), '[]'::jsonb) from (
        select b.ord, b.label, count(l.id) as listings
        from (values (1, 'Cho tặng', 0, 0), (2, 'Dưới 100k', 1, 99999), (3, '100k–300k', 100000, 299999),
                     (4, '300k–1 triệu', 300000, 999999), (5, '1–5 triệu', 1000000, 4999999), (6, 'Trên 5 triệu', 5000000, 9223372036854775807))
             b(ord, label, lo, hi)
        left join lst l on l.price between b.lo and b.hi
        group by b.ord, b.label) x),
    'hours', (select coalesce(jsonb_agg(jsonb_build_object('hour', h, 'actions', n) order by h), '[]'::jsonb) from (
        select g.h, (select count(*) from real_acts a where a.at >= now() - interval '30 days'
                       and extract(hour from a.at at time zone tz) = g.h) n
        from generate_series(0, 23) g(h)) x),
    'top_listings', (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
        select l.id, l.title, l.price, l.status, l.category, count(c.id) as asks
        from lst l join convs c on c.listing_id = l.id
        where c.created_at >= t0 group by l.id, l.title, l.price, l.status, l.category, l.created_at
        order by count(c.id) desc, l.created_at desc limit 8) x),
    'stale', (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
        select l.id, l.title, l.price, l.category, l.created_at,
          (today - (l.created_at at time zone tz)::date) as age_days
        from lst l where l.status = 'available' and l.created_at < now() - interval '7 days'
          and not exists (select 1 from convs c where c.listing_id = l.id)
        order by l.created_at limit 8) x),
    'top_sellers', (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
        select p.id, p.name, count(*) as listings, count(*) filter (where l.status = 'sold') as sold
        from lst l join public.profiles p on p.id = l.owner_id
        where l.created_at >= t0 group by p.id, p.name order by count(*) desc limit 8) x),
    'signup_channels', (select coalesce(jsonb_agg(jsonb_build_object('name', ch, 'accounts', n) order by n desc), '[]'::jsonb) from (
        select coalesce(u.raw_app_meta_data->>'provider', 'email') ch, count(*) n
        from auth.users u join people p on p.id = u.id group by 1) x),
    'excluded', jsonb_build_object(
      'internal_accounts', (select count(*) from internal),
      'team_listings', (select count(*) from public.listings l where l.owner_id in (select id from internal)),
      'test_listings', (select count(*) from public.listings l where private.report_is_test_title(l.title)
                          or exists (select 1 from private.report_exclusions e where e.kind = 'listing' and e.target = l.id)),
      'hidden_listings', (select count(*) from public.listings l where l.status = 'hidden' or l.moderated
                          or exists (select 1 from private.auto_hidden_listings h where h.listing_id = l.id)))
  ) into result;
  return result;
end $$;

-- Danh sách tài khoản nội bộ và ứng viên (người đăng nhiều tin) để quản trị viên đánh dấu.
create or replace function public.admin_report_exclusions()
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.has_permission('analytics.view') then
    raise exception 'Không có quyền xem báo cáo quản trị' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'accounts', (select coalesce(jsonb_agg(x order by x.internal desc, x.listings desc), '[]'::jsonb) from (
      select p.id, p.name, p.created_at,
        (select count(*) from public.listings l where l.owner_id = p.id) as listings,
        exists (select 1 from private.report_internal_accounts() i where i.id = p.id) as internal,
        (select string_agg(distinct i.why, ', ') from private.report_internal_accounts() i where i.id = p.id) as why,
        exists (select 1 from private.report_exclusions e where e.kind = 'account' and e.target = p.id) as manual
      from public.profiles p
      where exists (select 1 from private.report_internal_accounts() i where i.id = p.id)
         or p.id in (select l.owner_id from public.listings l group by l.owner_id order by count(*) desc limit 30)) x),
    'listings', (select coalesce(jsonb_agg(x order by x.created_at desc), '[]'::jsonb) from (
      select l.id, l.title, l.created_at,
        exists (select 1 from private.report_exclusions e where e.kind = 'listing' and e.target = l.id) as manual
      from public.listings l
      where private.report_is_test_title(l.title)
         or exists (select 1 from private.report_exclusions e where e.kind = 'listing' and e.target = l.id)
      limit 50) x));
end $$;

create or replace function public.admin_set_report_exclusion(p_kind text, p_target uuid, p_excluded boolean, p_reason text default '')
returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not public.has_permission('analytics.view') then
    raise exception 'Không có quyền xem báo cáo quản trị' using errcode = '42501';
  end if;
  if p_kind not in ('account', 'listing') then raise exception 'Loại không hợp lệ'; end if;
  if p_excluded then
    insert into private.report_exclusions(kind, target, reason, added_by)
    values (p_kind, p_target, left(coalesce(p_reason, ''), 200), auth.uid())
    on conflict (kind, target) do update set reason = excluded.reason, added_by = excluded.added_by, added_at = now();
  else
    delete from private.report_exclusions where kind = p_kind and target = p_target;
  end if;
end $$;

revoke all on function public.admin_growth_report(integer, boolean), public.admin_report_exclusions(),
  public.admin_set_report_exclusion(text, uuid, boolean, text) from public, anon;
grant execute on function public.admin_growth_report(integer, boolean), public.admin_report_exclusions(),
  public.admin_set_report_exclusion(text, uuid, boolean, text) to authenticated;
