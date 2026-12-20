-- Anti-spam limits, auto-hide after reports, ranked and typo-tolerant search.
-- 20/12/2026. Applied to passy-staging first.

-- 1. Rate limits per account ------------------------------------------------
-- Counted against the account's own recent rows. Only direct client writes
-- (role authenticated) are limited; Passy's own functions that write as their
-- owner, such as bulk import and offers, are not.
create index if not exists messages_sender_recent on public.messages (sender_id, created_at desc);
create index if not exists conversations_buyer_recent on public.conversations (buyer_id, created_at desc);
create index if not exists listings_owner_recent on public.listings (owner_id, created_at desc);
create index if not exists reports_reporter_recent on public.reports (reporter_id, created_at desc);

create or replace function private.enforce_rate_limit()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
  short_count int;
  day_count int;
begin
  if current_user <> 'authenticated' or actor is null then
    return new;
  end if;
  case tg_table_name
  when 'messages' then
    select count(*) filter (where created_at > now() - interval '1 minute'), count(*)
      into short_count, day_count
      from public.messages where sender_id = actor and created_at > now() - interval '1 day';
    if short_count >= 20 then
      raise exception 'Bạn đang gửi tin nhắn quá nhanh. Vui lòng đợi một phút rồi gửi tiếp.' using errcode = 'P0001';
    elsif day_count >= 500 then
      raise exception 'Bạn đã gửi 500 tin nhắn hôm nay. Vui lòng quay lại sau.' using errcode = 'P0001';
    end if;
  when 'conversations' then
    select count(*) filter (where created_at > now() - interval '1 hour'), count(*)
      into short_count, day_count
      from public.conversations where buyer_id = actor and created_at > now() - interval '1 day';
    if short_count >= 15 then
      raise exception 'Bạn đã bắt đầu nhiều cuộc trò chuyện trong một giờ. Vui lòng đợi một lát.' using errcode = 'P0001';
    elsif day_count >= 50 then
      raise exception 'Bạn đã bắt đầu 50 cuộc trò chuyện hôm nay. Vui lòng quay lại ngày mai.' using errcode = 'P0001';
    end if;
  when 'listings' then
    select count(*) filter (where created_at > now() - interval '1 hour'), count(*)
      into short_count, day_count
      from public.listings where owner_id = actor and created_at > now() - interval '1 day';
    if short_count >= 10 then
      raise exception 'Bạn đã đăng 10 tin trong một giờ. Vui lòng đợi một lát rồi đăng tiếp.' using errcode = 'P0001';
    elsif day_count >= 30 then
      raise exception 'Bạn đã đăng 30 tin hôm nay. Vui lòng quay lại ngày mai.' using errcode = 'P0001';
    end if;
  when 'reports' then
    select count(*) filter (where created_at > now() - interval '1 hour'), count(*)
      into short_count, day_count
      from public.reports where reporter_id = actor and created_at > now() - interval '1 day';
    if short_count >= 10 then
      raise exception 'Bạn đã gửi nhiều báo cáo trong một giờ. Vui lòng đợi một lát.' using errcode = 'P0001';
    elsif day_count >= 30 then
      raise exception 'Bạn đã gửi 30 báo cáo hôm nay. Vui lòng quay lại ngày mai.' using errcode = 'P0001';
    end if;
  else
    null;
  end case;
  return new;
end;
$$;

revoke all on function private.enforce_rate_limit() from public, anon, authenticated;

drop trigger if exists rate_limit on public.messages;
create trigger rate_limit before insert on public.messages
  for each row execute function private.enforce_rate_limit();
drop trigger if exists rate_limit on public.conversations;
create trigger rate_limit before insert on public.conversations
  for each row execute function private.enforce_rate_limit();
drop trigger if exists rate_limit on public.listings;
create trigger rate_limit before insert on public.listings
  for each row execute function private.enforce_rate_limit();
drop trigger if exists rate_limit on public.reports;
create trigger rate_limit before insert on public.reports
  for each row execute function private.enforce_rate_limit();

-- 2. Auto-hide a listing after 3 different people report it ----------------
-- The listing is set to moderated (hidden from everyone but its owner and
-- staff) until staff handle the reports. If staff resolve every report
-- without hiding it, it comes back by itself.
create table if not exists private.auto_hidden_listings (
  listing_id uuid primary key references public.listings(id) on delete cascade,
  reporters integer not null,
  hidden_at timestamptz not null default now()
);
alter table private.auto_hidden_listings enable row level security;

create or replace function private.auto_hide_reported_listing()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  reporters int;
  hidden uuid;
begin
  if new.message_id is not null or new.listing_id is null then
    return null;
  end if;
  select count(distinct r.reporter_id) into reporters
    from public.reports r
    join public.listings l on l.id = r.listing_id
   where r.listing_id = new.listing_id and r.message_id is null
     and not r.resolved and r.reporter_id <> l.owner_id;
  if reporters >= 3 then
    update public.listings set moderated = true
     where id = new.listing_id and not moderated and status <> 'hidden'
     returning id into hidden;
    if hidden is not null then
      insert into private.auto_hidden_listings(listing_id, reporters)
      values (hidden, reporters) on conflict (listing_id) do nothing;
    end if;
  end if;
  return null;
end;
$$;

create or replace function private.restore_auto_hidden_listing()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from private.auto_hidden_listings where listing_id = new.listing_id) then
    return null;
  end if;
  if exists (select 1 from public.reports
              where listing_id = new.listing_id and message_id is null and not resolved) then
    return null;
  end if;
  -- Staff who chose to hide it set status 'hidden'; leave that as it is.
  update public.listings set moderated = false
   where id = new.listing_id and status <> 'hidden';
  delete from private.auto_hidden_listings where listing_id = new.listing_id;
  return null;
end;
$$;

revoke all on function private.auto_hide_reported_listing() from public, anon, authenticated;
revoke all on function private.restore_auto_hidden_listing() from public, anon, authenticated;

drop trigger if exists auto_hide_reported on public.reports;
create trigger auto_hide_reported after insert on public.reports
  for each row execute function private.auto_hide_reported_listing();
drop trigger if exists restore_auto_hidden on public.reports;
create trigger restore_auto_hidden after update of resolved on public.reports
  for each row when (new.resolved and not old.resolved and new.message_id is null)
  execute function private.restore_auto_hidden_listing();

-- 3. Ranked, typo-tolerant search in the market feed ------------------------
-- With a search term and no explicit sort, the best matches come first: an
-- exact accent-insensitive match scores above 1, a near match (a typo, a
-- missing letter) scores its trigram word similarity. Terms of 4 or more
-- letters also find near matches (word similarity 0.65 or more). Pages continue with the last row's
-- _score, created_at and id. sort 'newest', 'low' and 'high' work as before.
drop function if exists public.market_feed(text[], text, text, text, timestamptz, uuid, integer, text, bigint);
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
  before_score numeric default null
)
returns setof jsonb
language sql
stable
set search_path = ''
as $$
  with q as (
    select n.raw,
           replace(replace(replace(n.raw, '\', '\\'), '%', '\%'), '_', '\_') as pattern,
           n.raw <> '' and coalesce(sort, '') in ('', 'relevance') as ranked,
           char_length(n.raw) >= 4 as fuzzy
    from (select public.passy_fold(btrim(coalesce(term, ''))) as raw) n
  ), page as (
    select l.id, l.owner_id, l.title, l.price, l.category, l.area, l.image_path,
           l.status, l.created_at, l.pickup_lat, l.pickup_lng, l.handled_by_passy,
           s.score as _score
    from public.listings l
    cross join q
    cross join lateral (
      select case when q.raw = '' then null::numeric else round((
        case when public.passy_fold(l.title) like '%' || q.pattern || '%' then 1 else 0 end
        + extensions.word_similarity(q.raw, public.passy_fold(l.title)))::numeric, 4) end as score
    ) s
    where (areas is null or l.area = any(areas))
      and (coalesce(kind, '') = '' or l.category = kind)
      and (coalesce(sale_mode, '') = ''
           or ((l.price = 0 or l.category = 'Cho tặng') = (sale_mode = 'gift')))
      and (q.raw = '' or s.score >= 1 or (q.fuzzy and s.score >= 0.65))
      and (before_id is null or case
        when coalesce(sort, '') = 'low' then (l.price, l.id) > (coalesce(before_price, 0), before_id)
        when coalesce(sort, '') = 'high' then (l.price, l.id) < (coalesce(before_price, 0), before_id)
        when q.ranked then (s.score, l.created_at, l.id) < (coalesce(before_score, 0), before_at, before_id)
        else (l.created_at, l.id) < (before_at, before_id)
      end)
    order by
      case when sort = 'low' then l.price end asc,
      case when sort = 'low' then l.id end asc,
      case when sort = 'high' then l.price end desc,
      case when sort = 'high' then l.id end desc,
      case when q.ranked then s.score end desc,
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
    p.created_at desc, p.id desc
$$;

grant execute on function public.market_feed(text[], text, text, text, timestamptz, uuid, integer, text, bigint, numeric)
  to anon, authenticated;

-- 4. Reporting works again --------------------------------------------------
-- Since 024_chat_enhancements, every report insert by a signed-in user failed
-- with "infinite recursion detected in policy for relation reports": the
-- insert check read messages, whose staff policy reads reports. The message
-- check now runs in a function that reads the tables directly.
create or replace function public.can_report_message(message uuid, listing uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.messages m join public.conversations c on c.id = m.conversation_id
    where m.id = message and c.listing_id = listing
      and m.sender_id <> (select auth.uid())
      and (select auth.uid()) in (c.buyer_id, c.seller_id)
  )
$$;
revoke all on function public.can_report_message(uuid, uuid) from public, anon;
grant execute on function public.can_report_message(uuid, uuid) to authenticated;

drop policy if exists reports_message_scope on public.reports;
create policy reports_message_scope on public.reports as restrictive
  for insert to authenticated with check (
    message_id is null or public.can_report_message(message_id, listing_id)
  );
