-- Ghi dữ liệu để quản trị về sau, khi tin đăng nhiều lên.
-- 1) Lịch sử tin đăng: mỗi lần tạo tin, đổi trạng thái, ẩn/hiện do kiểm duyệt, đổi giá hoặc xóa hẳn.
--    Biết được tin bán lúc nào, ẩn lúc nào, giảm giá mấy lần, kể cả khi tin đã bị xóa.
-- 2) Sự kiện hành vi: lượt xem tin, bấm liên hệ, lưu/bỏ lưu, chia sẻ, tìm kiếm, đổi bộ lọc, mở app.
--    App gửi theo lô qua hàm track_events; giữ 180 ngày rồi tự xóa.
-- 3) Số liệu chốt theo ngày: mỗi đêm chốt tổng số của ngày hôm trước (giờ Việt Nam), để số của
--    ngày cũ không đổi khi tin hay tài khoản bị xóa về sau.
-- Mọi bảng nằm trong schema private (app không đọc trực tiếp). Chỉ nhân sự có quyền analytics.view
-- đọc được, qua hàm admin_activity_summary.

-- Ngày lưu tin (trước đây không có). Lượt lưu cũ để trống ngày vì không biết lưu lúc nào.
alter table public.favorites add column if not exists created_at timestamptz;
alter table public.favorites alter column created_at set default now();

-- ---------------------------------------------------------------- 1. Lịch sử tin đăng
create table if not exists private.listing_history (
  id bigint generated always as identity primary key,
  listing_id uuid not null,              -- không khóa ngoại: giữ lịch sử cả khi tin bị xóa
  owner_id uuid,
  event text not null check (event in ('created', 'status', 'moderated', 'price', 'deleted', 'backfill')),
  from_value text,
  to_value text,
  actor_id uuid,
  actor_kind text not null check (actor_kind in ('owner', 'staff', 'system')),
  created_at timestamptz not null default now()
);
create index if not exists listing_history_listing_idx on private.listing_history(listing_id, created_at);
create index if not exists listing_history_event_idx on private.listing_history(event, created_at);
alter table private.listing_history enable row level security;
revoke all on private.listing_history from public, anon, authenticated;

create or replace function private.record_listing_history()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  owner uuid := coalesce(new.owner_id, old.owner_id);
  kind text := case when actor is null then 'system' when actor = coalesce(new.owner_id, old.owner_id) then 'owner' else 'staff' end;
begin
  if tg_op = 'INSERT' then
    insert into private.listing_history(listing_id, owner_id, event, to_value, actor_id, actor_kind)
    values (new.id, owner, 'created', new.status, actor, kind);
    return new;
  elsif tg_op = 'DELETE' then
    insert into private.listing_history(listing_id, owner_id, event, from_value, actor_id, actor_kind)
    values (old.id, owner, 'deleted', old.status, actor, kind);
    return old;
  end if;
  if new.status is distinct from old.status then
    insert into private.listing_history(listing_id, owner_id, event, from_value, to_value, actor_id, actor_kind)
    values (new.id, owner, 'status', old.status, new.status, actor, kind);
  end if;
  if new.moderated is distinct from old.moderated then
    insert into private.listing_history(listing_id, owner_id, event, from_value, to_value, actor_id, actor_kind)
    values (new.id, owner, 'moderated', old.moderated::text, new.moderated::text, actor, kind);
  end if;
  if new.price is distinct from old.price then
    insert into private.listing_history(listing_id, owner_id, event, from_value, to_value, actor_id, actor_kind)
    values (new.id, owner, 'price', old.price::text, new.price::text, actor, kind);
  end if;
  return new;
end $$;
revoke all on function private.record_listing_history() from public, anon, authenticated;

drop trigger if exists record_listing_history on public.listings;
create trigger record_listing_history
  after insert or update of status, moderated, price or delete on public.listings
  for each row execute function private.record_listing_history();

-- Một lần: ghi mốc tạo tin và trạng thái hiện tại của mọi tin đang có (lịch sử cũ hơn không phục hồi được).
insert into private.listing_history(listing_id, owner_id, event, to_value, actor_kind, created_at)
select l.id, l.owner_id, 'created', null, 'system', l.created_at
from public.listings l
where not exists (select 1 from private.listing_history h where h.listing_id = l.id);
insert into private.listing_history(listing_id, owner_id, event, to_value, actor_kind)
select l.id, l.owner_id, 'backfill', l.status || case when l.moderated then ' (bị ẩn kiểm duyệt)' else '' end, 'system'
from public.listings l
where not exists (select 1 from private.listing_history h where h.listing_id = l.id and h.event = 'backfill');

-- ---------------------------------------------------------------- 2. Sự kiện hành vi
create table if not exists private.analytics_events (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  event text not null,
  user_id uuid,                 -- null khi chưa đăng nhập
  session_id text not null,     -- mã ngẫu nhiên mỗi lần mở app
  listing_id uuid,
  query text,                   -- từ khóa tìm kiếm, đã che số điện thoại và email
  result_count integer,
  props jsonb not null default '{}'::jsonb,
  platform text
);
create index if not exists analytics_events_time_idx on private.analytics_events(created_at);
create index if not exists analytics_events_event_idx on private.analytics_events(event, created_at);
create index if not exists analytics_events_listing_idx on private.analytics_events(listing_id, created_at) where listing_id is not null;
create index if not exists analytics_events_session_idx on private.analytics_events(session_id, created_at);
alter table private.analytics_events enable row level security;
revoke all on private.analytics_events from public, anon, authenticated;

-- App gửi một mảng sự kiện. Người dùng chỉ ghi được sự kiện của chính mình: user_id lấy từ phiên đăng nhập.
create or replace function public.track_events(events jsonb)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  allowed constant text[] := array['session_start', 'listing_view', 'contact_click', 'favorite_add',
    'favorite_remove', 'share', 'search', 'filter'];
  e jsonb;
  sid text;
  recent int;
  written int := 0;
  q text;
  lid uuid;
begin
  if events is null or jsonb_typeof(events) <> 'array' then return 0; end if;
  if jsonb_array_length(events) > 50 then raise exception 'Quá nhiều sự kiện' using errcode = '22023'; end if;
  for e in select * from jsonb_array_elements(events) loop
    if jsonb_typeof(e) <> 'object' or not (e->>'event' = any(allowed)) then continue; end if;
    sid := left(coalesce(nullif(btrim(e->>'session'), ''), 'none'), 40);
    -- Chặn gửi dồn: tối đa 600 sự kiện mỗi phiên trong 10 phút.
    if written = 0 then
      select count(*) into recent from private.analytics_events a
      where a.session_id = sid and a.created_at > now() - interval '10 minutes';
      if recent > 600 then return 0; end if;
    end if;
    lid := null;
    begin lid := nullif(e->>'listing', '')::uuid; exception when others then lid := null; end;
    q := left(btrim(coalesce(e->>'query', '')), 100);
    q := regexp_replace(q, '[[:alnum:]._%+-]+@[[:alnum:].-]+', '[email]', 'g');
    q := regexp_replace(q, '\+?[0-9][0-9 .-]{7,}[0-9]', '[số]', 'g');
    insert into private.analytics_events(event, user_id, session_id, listing_id, query, result_count, props, platform)
    values (
      e->>'event', actor, sid, lid, nullif(q, ''),
      case when jsonb_typeof(e->'count') = 'number' then least(greatest((e->>'count')::numeric, 0), 1000000)::int end,
      case when jsonb_typeof(e->'props') = 'object' and length((e->'props')::text) <= 1000 then e->'props' else '{}'::jsonb end,
      left(e->>'platform', 20)
    );
    written := written + 1;
  end loop;
  return written;
end $$;
revoke all on function public.track_events(jsonb) from public;
grant execute on function public.track_events(jsonb) to anon, authenticated;

-- ---------------------------------------------------------------- 3. Số liệu chốt theo ngày
create table if not exists private.daily_stats (
  day date primary key,          -- ngày theo giờ Việt Nam
  stats jsonb not null,
  computed_at timestamptz not null default now()
);
alter table private.daily_stats enable row level security;
revoke all on private.daily_stats from public, anon, authenticated;

create or replace function private.snapshot_daily_stats(target date default ((now() at time zone 'Asia/Ho_Chi_Minh')::date - 1))
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  t0 timestamptz := (target::timestamp) at time zone 'Asia/Ho_Chi_Minh';
  t1 timestamptz := ((target + 1)::timestamp) at time zone 'Asia/Ho_Chi_Minh';
  result jsonb;
begin
  select jsonb_build_object(
    'listings_total', (select count(*) from public.listings),
    'listings_available', (select count(*) from public.listings where status = 'available' and not moderated),
    'listings_reserved', (select count(*) from public.listings where status = 'reserved'),
    'listings_sold_total', (select count(*) from public.listings where status = 'sold'),
    'listings_hidden', (select count(*) from public.listings where status = 'hidden' or moderated),
    'listings_new', (select count(*) from private.listing_history h where h.event = 'created' and h.to_value is not null and h.created_at >= t0 and h.created_at < t1),
    'listings_sold', (select count(distinct h.listing_id) from private.listing_history h where h.event = 'status' and h.to_value = 'sold' and h.created_at >= t0 and h.created_at < t1),
    'listings_hidden_new', (select count(distinct h.listing_id) from private.listing_history h where ((h.event = 'status' and h.to_value = 'hidden') or (h.event = 'moderated' and h.to_value = 'true')) and h.created_at >= t0 and h.created_at < t1),
    'listings_deleted', (select count(*) from private.listing_history h where h.event = 'deleted' and h.created_at >= t0 and h.created_at < t1),
    'price_changes', (select count(*) from private.listing_history h where h.event = 'price' and h.created_at >= t0 and h.created_at < t1),
    'users_total', (select count(*) from auth.users),
    'users_new', (select count(*) from auth.users u where u.created_at >= t0 and u.created_at < t1),
    'conversations_new', (select count(*) from public.conversations c where c.created_at >= t0 and c.created_at < t1),
    'messages_new', (select count(*) from public.messages m where m.created_at >= t0 and m.created_at < t1),
    'favorites_new', (select count(*) from public.favorites f where f.created_at >= t0 and f.created_at < t1),
    'appointments_new', (select count(*) from public.appointments a where a.created_at >= t0 and a.created_at < t1),
    'reports_new', (select count(*) from public.reports r where r.created_at >= t0 and r.created_at < t1),
    'sessions', (select count(distinct a.session_id) from private.analytics_events a where a.created_at >= t0 and a.created_at < t1),
    'active_users', (select count(distinct a.user_id) from private.analytics_events a where a.created_at >= t0 and a.created_at < t1),
    'events', coalesce((select jsonb_object_agg(x.event, x.n) from (
        select a.event, count(*) n from private.analytics_events a
        where a.created_at >= t0 and a.created_at < t1 group by a.event) x), '{}'::jsonb)
  ) into result;
  insert into private.daily_stats(day, stats) values (target, result)
  on conflict (day) do update set stats = excluded.stats, computed_at = now();
  return result;
end $$;
revoke all on function private.snapshot_daily_stats(date) from public, anon, authenticated;

create or replace function private.purge_old_analytics()
returns void language sql security definer set search_path = '' as $$
  delete from private.analytics_events where created_at < now() - interval '180 days';
$$;
revoke all on function private.purge_old_analytics() from public, anon, authenticated;

-- Lịch chạy mỗi đêm (giờ máy chủ là UTC): 00:10 giờ Việt Nam chốt số ngày hôm trước, 00:20 dọn sự kiện quá 180 ngày.
create extension if not exists pg_cron;
do $$ begin
  perform cron.unschedule(jobid) from cron.job where jobname in ('passy-daily-stats', 'passy-purge-analytics');
  perform cron.schedule('passy-daily-stats', '10 17 * * *', 'select private.snapshot_daily_stats()');
  perform cron.schedule('passy-purge-analytics', '20 17 * * *', 'select private.purge_old_analytics()');
end $$;

-- ---------------------------------------------------------------- Đọc cho nhân sự có quyền analytics.view
create or replace function public.admin_activity_summary(from_day date default null, to_day date default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  d1 date := coalesce(to_day, (now() at time zone 'Asia/Ho_Chi_Minh')::date);
  d0 date := coalesce(from_day, d1 - 29);
  t0 timestamptz;
  t1 timestamptz;
begin
  if not public.has_permission('analytics.view') then
    raise exception 'Tài khoản chưa được cấp quyền xem báo cáo' using errcode = '42501';
  end if;
  if d1 < d0 or d1 - d0 > 366 then raise exception 'Khoảng ngày không hợp lệ' using errcode = '22023'; end if;
  t0 := (d0::timestamp) at time zone 'Asia/Ho_Chi_Minh';
  t1 := ((d1 + 1)::timestamp) at time zone 'Asia/Ho_Chi_Minh';
  return jsonb_build_object(
    'from', d0, 'to', d1,
    'events_by_day', coalesce((select jsonb_agg(x order by x.day) from (
        select (a.created_at at time zone 'Asia/Ho_Chi_Minh')::date as day, a.event, count(*) as n,
               count(distinct a.session_id) as sessions
        from private.analytics_events a where a.created_at >= t0 and a.created_at < t1
        group by 1, 2) x), '[]'::jsonb),
    'top_searches', coalesce((select jsonb_agg(x) from (
        select lower(a.query) as query, count(*) as n, min(a.result_count) as min_results
        from private.analytics_events a
        where a.event = 'search' and a.query is not null and a.created_at >= t0 and a.created_at < t1
        group by 1 order by 2 desc limit 30) x), '[]'::jsonb),
    'searches_without_results', coalesce((select jsonb_agg(x) from (
        select lower(a.query) as query, count(*) as n
        from private.analytics_events a
        where a.event = 'search' and a.query is not null and a.result_count = 0 and a.created_at >= t0 and a.created_at < t1
        group by 1 order by 2 desc limit 30) x), '[]'::jsonb),
    'top_viewed', coalesce((select jsonb_agg(x) from (
        select a.listing_id, l.title, count(*) as views, count(distinct a.session_id) as viewers
        from private.analytics_events a left join public.listings l on l.id = a.listing_id
        where a.event = 'listing_view' and a.created_at >= t0 and a.created_at < t1
        group by 1, 2 order by 3 desc limit 30) x), '[]'::jsonb),
    'listing_changes_by_day', coalesce((select jsonb_agg(x order by x.day) from (
        select (h.created_at at time zone 'Asia/Ho_Chi_Minh')::date as day, h.event, h.to_value, count(*) as n
        from private.listing_history h
        where h.event <> 'backfill' and not (h.event = 'created' and h.to_value is null) and h.created_at >= t0 and h.created_at < t1
        group by 1, 2, 3) x), '[]'::jsonb),
    'daily_stats', coalesce((select jsonb_agg(jsonb_build_object('day', s.day) || s.stats order by s.day)
        from private.daily_stats s where s.day between d0 and d1), '[]'::jsonb)
  );
end $$;
revoke all on function public.admin_activity_summary(date, date) from public, anon;
grant execute on function public.admin_activity_summary(date, date) to authenticated;
