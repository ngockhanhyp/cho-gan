-- Trạng thái "đã đọc" của từng thành viên cho từng cuộc trò chuyện, lưu trên máy chủ.
-- Trước đây chỉ lưu trong bộ nhớ của trình duyệt/ứng dụng, nên đọc ở thiết bị này
-- (hoặc đăng nhập lại ở cửa sổ/trình duyệt khác) thì thiết bị kia vẫn báo chưa đọc.
-- Đồng thời: số tin chưa xem của quản trị không còn tính các cuộc trò chuyện mà chính
-- nhân sự đó là người mua/người bán (những cuộc đó đã có chấm ở mục Trò chuyện của họ).

create table if not exists public.conversation_reads (
  user_id uuid not null references auth.users(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  last_read_at timestamptz,
  last_read_message_id uuid,
  meeting_event text check (meeting_event is null or length(meeting_event) <= 200),
  updated_at timestamptz not null default now(),
  primary key (user_id, conversation_id)
);
create index if not exists conversation_reads_conversation_idx on public.conversation_reads(conversation_id);
alter table public.conversation_reads enable row level security;
drop policy if exists conversation_reads_own on public.conversation_reads;
create policy conversation_reads_own on public.conversation_reads
  for select to authenticated using (user_id = (select auth.uid()));
revoke all on public.conversation_reads from public, anon, authenticated;
grant select on public.conversation_reads to authenticated;

-- Báo cho các thiết bị khác của cùng tài khoản (Realtime, theo RLS chỉ thấy dòng của mình).
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'conversation_reads') then
    alter publication supabase_realtime add table public.conversation_reads;
  end if;
end $$;

-- Ghi "đã đọc đến tin này" (chỉ tiến lên, không lùi) và/hoặc "đã xem cập nhật lịch hẹn này".
create or replace function public.mark_conversation_read(target uuid, message uuid default null, meeting text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare actor uuid := auth.uid(); conv record; read_at timestamptz;
begin
  if actor is null then raise exception 'Cần đăng nhập' using errcode = '42501'; end if;
  select c.buyer_id, c.seller_id into conv from public.conversations c where c.id = target;
  if not found or actor not in (conv.buyer_id, conv.seller_id) then
    raise exception 'Không tìm thấy cuộc trò chuyện' using errcode = '42501';
  end if;
  if meeting is not null and length(meeting) > 200 then raise exception 'Dữ liệu không hợp lệ' using errcode = '22023'; end if;
  if message is not null then
    select m.created_at into read_at from public.messages m where m.id = message and m.conversation_id = target;
  end if;
  if read_at is null and meeting is null then return; end if;
  insert into public.conversation_reads as r(user_id, conversation_id, last_read_at, last_read_message_id, meeting_event, updated_at)
  values (actor, target, read_at, case when read_at is not null then message end, meeting, now())
  on conflict (user_id, conversation_id) do update set
    last_read_message_id = case when excluded.last_read_at is not null
                                 and excluded.last_read_at >= coalesce(r.last_read_at, '-infinity')
                                then excluded.last_read_message_id else r.last_read_message_id end,
    last_read_at = greatest(r.last_read_at, excluded.last_read_at),
    meeting_event = coalesce(excluded.meeting_event, r.meeting_event),
    updated_at = now();
end $$;
revoke all on function public.mark_conversation_read(uuid, uuid, text) from public, anon;
grant execute on function public.mark_conversation_read(uuid, uuid, text) to authenticated;

create or replace function public.staff_chat_inbox(reason text, page_no int default 0,
    search_term text default '', view_mode text default 'all')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := auth.uid(); floor_at timestamptz; result jsonb; unread_total int;
begin
  if actor is null or not public.has_permission('messages.read') then
    raise exception 'Tài khoản chưa được cấp quyền đọc hội thoại' using errcode = '42501';
  end if;
  perform private.check_chat_reason(reason);
  if page_no is null or page_no not between 0 and 100000 then raise exception 'Trang không hợp lệ'; end if;
  if view_mode not in ('all', 'unread', 'waiting') then raise exception 'Bộ lọc không hợp lệ'; end if;
  perform private.log_chat_access(actor, 'Giám sát hội thoại', reason);
  floor_at := private.chat_seen_floor(actor);

  select count(*) into unread_total
  from public.staff_chat_activity a
  join public.conversations c on c.id = a.conversation_id
  left join private.staff_chat_seen s on s.staff_id = actor and s.conversation_id = a.conversation_id
  where not a.last_from_staff and a.last_sender_id is distinct from actor
    and actor is distinct from c.buyer_id and actor is distinct from c.seller_id
    and a.last_message_at > floor_at and a.last_message_at > coalesce(s.seen_at, '-infinity');

  with base as (
    select c.id, c.created_at, c.buyer_id, c.seller_id, c.listing_id,
           coalesce(a.last_message_at, c.created_at) as last_at, a.last_sender_id, coalesce(a.last_from_staff, false) as last_from_staff,
           a.last_message_at is not null and not a.last_from_staff and a.last_sender_id is distinct from actor
             and actor is distinct from c.buyer_id and actor is distinct from c.seller_id
             and a.last_message_at > floor_at and a.last_message_at > coalesce(s.seen_at, '-infinity') as unread,
           a.last_message_at is not null and not a.last_from_staff
             and a.last_message_at < now() - interval '3 hours' and a.last_message_at > now() - interval '7 days' as waiting
    from public.conversations c
    left join public.staff_chat_activity a on a.conversation_id = c.id
    left join private.staff_chat_seen s on s.staff_id = actor and s.conversation_id = c.id
    join public.listings l on l.id = c.listing_id
    join public.profiles b on b.id = c.buyer_id
    join public.profiles sl on sl.id = c.seller_id
    where (coalesce(search_term, '') = '' or concat_ws(' ', l.title, b.name, sl.name, c.id) ilike '%' || search_term || '%')
  ), picked as (
    select * from base
    where view_mode = 'all' or (view_mode = 'unread' and unread) or (view_mode = 'waiting' and waiting)
    order by last_at desc, id
    limit 30 offset page_no * 30
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id,
      'created_at', p.created_at,
      'last_at', p.last_at,
      'unread', p.unread,
      'waiting', p.waiting,
      'listing', jsonb_build_object('id', l.id, 'title', l.title, 'price', l.price, 'status', l.status, 'image_path', l.image_path),
      'buyer', jsonb_build_object('id', b.id, 'name', b.name, 'avatar', private.member_avatar(b.id)),
      'seller', jsonb_build_object('id', sl.id, 'name', sl.name, 'avatar', private.member_avatar(sl.id)),
      'last', (select jsonb_build_object(
          'body', left(case when m.image_path is not null and coalesce(m.body, '') in ('', '[Ảnh]', '📷 Ảnh') then 'Đã gửi một ảnh' else m.body end, 120),
          'at', m.created_at,
          'role', case when m.sender_id = p.buyer_id then 'buyer' when m.sender_id = p.seller_id then 'seller' else 'staff' end)
        from public.messages m
        where m.conversation_id = p.id
          and (m.admin_notice_shown or (m.sender_id is distinct from p.buyer_id and m.sender_id is distinct from p.seller_id))
        order by m.created_at desc, m.id desc limit 1)
    ) order by p.last_at desc, p.id), '[]'::jsonb)
  into result
  from picked p
  join public.listings l on l.id = p.listing_id
  join public.profiles b on b.id = p.buyer_id
  join public.profiles sl on sl.id = p.seller_id;

  return jsonb_build_object('items', result, 'unread', unread_total);
end $$;

create or replace function public.staff_chat_alerts()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare actor uuid := auth.uid(); floor_at timestamptz; n int;
begin
  if actor is null or not public.has_permission('messages.read') then
    return jsonb_build_object('unread', 0, 'mode', 'off', 'allowed', false);
  end if;
  floor_at := private.chat_seen_floor(actor);
  select count(*) into n
  from public.staff_chat_activity a
  join public.conversations c on c.id = a.conversation_id
  left join private.staff_chat_seen s on s.staff_id = actor and s.conversation_id = a.conversation_id
  where not a.last_from_staff and a.last_sender_id is distinct from actor
    and actor is distinct from c.buyer_id and actor is distinct from c.seller_id
    and a.last_message_at > floor_at and a.last_message_at > coalesce(s.seen_at, '-infinity');
  return jsonb_build_object('unread', n, 'allowed', true,
    'mode', coalesce((select p.alert_mode from private.staff_chat_prefs p where p.staff_id = actor), 'all'));
end $$;
