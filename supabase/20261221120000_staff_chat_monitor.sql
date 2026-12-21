-- Giám sát hội thoại cho quản trị viên.
-- * Xem cuộc trò chuyện như màn chat của hai bên (staff_chat_inbox, staff_chat_thread).
-- * Trả lời trong cuộc chat dưới tên "Passy hỗ trợ" (staff_chat_reply, quyền messages.reply).
--   Tin của quản trị là tin có sender_id không phải người mua hay người bán; RLS không cho
--   người dùng thường chèn tin như vậy, chỉ hàm này (security definer) làm được.
-- * Thông báo tin mới cho quản trị: bảng tín hiệu staff_chat_activity (không chứa nội dung,
--   phát qua Realtime cho người có quyền messages.read), số chưa xem (staff_chat_alerts),
--   chế độ thông báo đẩy (set_staff_chat_alerts) và danh sách người nhận push
--   (push_chat_monitor_targets, chỉ service_role gọi được, gom 10 phút mỗi cuộc chat).
-- Mọi lần mở danh sách hoặc một cuộc chat đều phải có lý do và được ghi vào moderation_log.

insert into private.staff_permissions(key, label)
values ('messages.reply', 'Trả lời hội thoại dưới tên Passy hỗ trợ')
on conflict (key) do nothing;
insert into private.staff_role_permissions(role_key, permission)
select r.key, 'messages.reply' from private.staff_roles r
where exists (select 1 from private.staff_role_permissions p where p.role_key = r.key and p.permission = 'messages.read')
on conflict do nothing;

-- Ảnh đại diện hợp lệ của một thành viên (chỉ đường dẫn trong thư mục của chính họ).
create or replace function private.member_avatar(member uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case when u.raw_user_meta_data->>'passy_avatar_path' like member::text || '/avatar-%'
    then u.raw_user_meta_data->>'passy_avatar_path' end
  from auth.users u where u.id = member;
$$;
revoke all on function private.member_avatar(uuid) from public, anon, authenticated;

-- Tín hiệu "có tin mới" theo cuộc chat. Không có nội dung tin nhắn.
create table if not exists public.staff_chat_activity (
  conversation_id uuid primary key references public.conversations(id) on delete cascade,
  last_message_at timestamptz not null,
  last_sender_id uuid,
  last_from_staff boolean not null default false
);
create index if not exists staff_chat_activity_recent on public.staff_chat_activity (last_message_at desc);
alter table public.staff_chat_activity enable row level security;
revoke all on public.staff_chat_activity from anon, authenticated;
grant select on public.staff_chat_activity to authenticated;
create policy staff_chat_activity_read on public.staff_chat_activity
  for select to authenticated using ((select public.has_permission('messages.read')));
do $$ begin
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'staff_chat_activity') then
    alter publication supabase_realtime add table public.staff_chat_activity;
  end if;
end $$;

insert into public.staff_chat_activity(conversation_id, last_message_at, last_sender_id, last_from_staff)
select distinct on (m.conversation_id) m.conversation_id, m.created_at, m.sender_id,
       m.sender_id is distinct from c.buyer_id and m.sender_id is distinct from c.seller_id
from public.messages m join public.conversations c on c.id = m.conversation_id
order by m.conversation_id, m.created_at desc, m.id desc
on conflict (conversation_id) do nothing;

create or replace function private.track_staff_chat_activity()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.staff_chat_activity as a(conversation_id, last_message_at, last_sender_id, last_from_staff)
  select new.conversation_id, new.created_at, new.sender_id,
         new.sender_id is distinct from c.buyer_id and new.sender_id is distinct from c.seller_id
  from public.conversations c where c.id = new.conversation_id
  on conflict (conversation_id) do update
    set last_message_at = excluded.last_message_at, last_sender_id = excluded.last_sender_id,
        last_from_staff = excluded.last_from_staff
    where a.last_message_at <= excluded.last_message_at;
  return new;
exception when others then
  return new; -- tín hiệu giám sát không bao giờ làm hỏng việc gửi tin
end $$;
create trigger staff_chat_activity after insert on public.messages
  for each row execute function private.track_staff_chat_activity();

create table if not exists private.staff_chat_seen (
  staff_id uuid not null references auth.users(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  seen_at timestamptz not null default now(),
  primary key (staff_id, conversation_id)
);
create table if not exists private.staff_chat_prefs (
  staff_id uuid primary key references auth.users(id) on delete cascade,
  alert_mode text not null default 'all' check (alert_mode in ('all', 'new', 'off')),
  all_seen_at timestamptz,
  updated_at timestamptz not null default now()
);
create table if not exists private.staff_chat_push_log (
  staff_id uuid not null references auth.users(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sent_at timestamptz not null default now(),
  primary key (staff_id, conversation_id)
);
revoke all on private.staff_chat_seen, private.staff_chat_prefs, private.staff_chat_push_log from public, anon, authenticated;

-- Ghi nhật ký truy cập, gom 30 phút cho cùng một người và cùng một nội dung.
create or replace function private.log_chat_access(actor uuid, what text, reason text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.moderation_log l
                 where l.actor_id = actor and l.created_at > now() - interval '30 minutes'
                   and l.action like what || ' · %') then
    insert into public.moderation_log(actor_id, action) values (actor, concat(what, ' · ', trim(reason)));
  end if;
end $$;
revoke all on function private.log_chat_access(uuid, text, text) from public, anon, authenticated;

create or replace function private.check_chat_reason(reason text)
returns void language plpgsql immutable set search_path = '' as $$
begin
  if length(trim(coalesce(reason, ''))) not between 5 and 300 then
    raise exception 'Cần ghi lý do truy cập (5–300 ký tự)' using errcode = '22023';
  end if;
end $$;
revoke all on function private.check_chat_reason(text) from public, anon, authenticated;

-- Mốc "đã xem" chung của một nhân sự: chưa từng bấm "đã xem hết" thì chỉ tính 3 ngày gần nhất.
create or replace function private.chat_seen_floor(staff uuid)
returns timestamptz language sql stable security definer set search_path = '' as $$
  select coalesce((select p.all_seen_at from private.staff_chat_prefs p where p.staff_id = staff),
                  now() - interval '3 days');
$$;
revoke all on function private.chat_seen_floor(uuid) from public, anon, authenticated;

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
  left join private.staff_chat_seen s on s.staff_id = actor and s.conversation_id = a.conversation_id
  where not a.last_from_staff and a.last_sender_id is distinct from actor
    and a.last_message_at > floor_at and a.last_message_at > coalesce(s.seen_at, '-infinity');

  with base as (
    select c.id, c.created_at, c.buyer_id, c.seller_id, c.listing_id,
           coalesce(a.last_message_at, c.created_at) as last_at, a.last_sender_id, coalesce(a.last_from_staff, false) as last_from_staff,
           a.last_message_at is not null and not a.last_from_staff and a.last_sender_id is distinct from actor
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

create or replace function public.staff_chat_thread(target uuid, reason text, before timestamptz default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := auth.uid(); conv record; result jsonb;
begin
  if actor is null or not public.has_permission('messages.read') then
    raise exception 'Tài khoản chưa được cấp quyền đọc hội thoại' using errcode = '42501';
  end if;
  perform private.check_chat_reason(reason);
  select c.*, l.title, l.price, l.status, l.image_path, l.moderated, b.name as buyer_name, s.name as seller_name
    into conv
  from public.conversations c
  join public.listings l on l.id = c.listing_id
  join public.profiles b on b.id = c.buyer_id
  join public.profiles s on s.id = c.seller_id
  where c.id = target;
  if not found then raise exception 'Không tìm thấy cuộc trò chuyện'; end if;
  perform private.log_chat_access(actor, concat('Đọc hội thoại ', target), reason);
  if before is null then
    insert into private.staff_chat_seen(staff_id, conversation_id, seen_at) values (actor, target, now())
    on conflict (staff_id, conversation_id) do update set seen_at = excluded.seen_at;
  end if;

  select coalesce(jsonb_agg(x.row order by x.created_at desc, x.id desc), '[]'::jsonb) into result from (
    select m.id, m.created_at, jsonb_build_object(
        'id', m.id, 'sender_id', m.sender_id, 'body', m.body, 'image_path', m.image_path,
        'reply_to_id', m.reply_to_id, 'created_at', m.created_at,
        'role', case when m.sender_id = conv.buyer_id then 'buyer' when m.sender_id = conv.seller_id then 'seller' else 'staff' end,
        'staff_name', case when m.sender_id is distinct from conv.buyer_id and m.sender_id is distinct from conv.seller_id
                           then (select p.name from public.profiles p where p.id = m.sender_id) end) as row
    from public.messages m
    where m.conversation_id = target
      and (m.admin_notice_shown or (m.sender_id is distinct from conv.buyer_id and m.sender_id is distinct from conv.seller_id))
      and (before is null or m.created_at < before)
    order by m.created_at desc, m.id desc
    limit 200
  ) x;

  return jsonb_build_object(
    'conversation', jsonb_build_object(
      'id', conv.id, 'created_at', conv.created_at,
      'listing', jsonb_build_object('id', conv.listing_id, 'title', conv.title, 'price', conv.price,
                                    'status', conv.status, 'image_path', conv.image_path, 'moderated', conv.moderated),
      'buyer', jsonb_build_object('id', conv.buyer_id, 'name', conv.buyer_name, 'avatar', private.member_avatar(conv.buyer_id)),
      'seller', jsonb_build_object('id', conv.seller_id, 'name', conv.seller_name, 'avatar', private.member_avatar(conv.seller_id)),
      'hidden_before_notice', (select count(*) from public.messages m where m.conversation_id = target and not m.admin_notice_shown
                                 and m.sender_id in (conv.buyer_id, conv.seller_id))),
    'messages', result,
    'can_reply', public.has_permission('messages.reply') and actor not in (conv.buyer_id, conv.seller_id));
end $$;

create or replace function public.staff_chat_reply(target uuid, body text, reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := auth.uid(); conv record; text_body text := trim(coalesce(body, '')); saved public.messages;
begin
  if actor is null or not public.has_permission('messages.reply') then
    raise exception 'Tài khoản chưa được cấp quyền trả lời hội thoại' using errcode = '42501';
  end if;
  perform private.check_chat_reason(reason);
  if length(text_body) not between 1 and 2000 then raise exception 'Tin nhắn cần từ 1 đến 2000 ký tự'; end if;
  select c.id, c.buyer_id, c.seller_id into conv from public.conversations c where c.id = target;
  if not found then raise exception 'Không tìm thấy cuộc trò chuyện'; end if;
  if actor in (conv.buyer_id, conv.seller_id) then
    raise exception 'Bạn đang là người mua hoặc người bán trong cuộc trò chuyện này. Hãy trả lời từ màn chat của bạn.';
  end if;
  if not exists (select 1 from public.profiles p where p.id = actor) then
    raise exception 'Tài khoản quản trị chưa có hồ sơ thành viên';
  end if;
  insert into public.messages(conversation_id, sender_id, body, admin_notice_shown)
  values (target, actor, text_body, true) returning * into saved;
  insert into public.moderation_log(actor_id, action)
  values (actor, concat('Trả lời hội thoại ', target, ' dưới tên Passy hỗ trợ · ', trim(reason)));
  insert into private.staff_chat_seen(staff_id, conversation_id, seen_at) values (actor, target, now())
  on conflict (staff_id, conversation_id) do update set seen_at = excluded.seen_at;
  return jsonb_build_object('id', saved.id, 'sender_id', saved.sender_id, 'body', saved.body,
    'created_at', saved.created_at, 'role', 'staff', 'image_path', null, 'reply_to_id', null);
end $$;

-- Số cuộc chat có tin mới chưa xem và chế độ thông báo. Không có quyền thì trả về 0, không báo lỗi.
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
  left join private.staff_chat_seen s on s.staff_id = actor and s.conversation_id = a.conversation_id
  where not a.last_from_staff and a.last_sender_id is distinct from actor
    and a.last_message_at > floor_at and a.last_message_at > coalesce(s.seen_at, '-infinity');
  return jsonb_build_object('unread', n, 'allowed', true,
    'mode', coalesce((select p.alert_mode from private.staff_chat_prefs p where p.staff_id = actor), 'all'));
end $$;

create or replace function public.set_staff_chat_alerts(mode text default null, mark_all_seen boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := auth.uid();
begin
  if actor is null or not public.has_permission('messages.read') then
    raise exception 'Tài khoản chưa được cấp quyền đọc hội thoại' using errcode = '42501';
  end if;
  if mode is not null and mode not in ('all', 'new', 'off') then raise exception 'Chế độ thông báo không hợp lệ'; end if;
  insert into private.staff_chat_prefs(staff_id, alert_mode, all_seen_at)
  values (actor, coalesce(mode, 'all'), case when mark_all_seen then now() end)
  on conflict (staff_id) do update
    set alert_mode = coalesce(mode, private.staff_chat_prefs.alert_mode),
        all_seen_at = case when mark_all_seen then now() else private.staff_chat_prefs.all_seen_at end,
        updated_at = now();
  return public.staff_chat_alerts();
end $$;

-- Người nhận push khi có tin mới giữa hai thành viên. Chỉ Edge Function send-push (service_role) gọi.
-- all: mọi tin, gom tối đa 1 thông báo mỗi 10 phút cho mỗi cuộc chat; new: chỉ tin đầu tiên của cuộc chat; off: tắt.
create or replace function public.push_chat_monitor_targets(msg uuid)
returns table(user_id uuid) language plpgsql security definer set search_path = '' as $$
declare m record; first_message boolean;
begin
  select x.id, x.conversation_id, x.sender_id, x.created_at, c.buyer_id, c.seller_id into m
  from public.messages x join public.conversations c on c.id = x.conversation_id where x.id = msg;
  if not found or m.sender_id not in (m.buyer_id, m.seller_id) then return; end if;
  first_message := not exists (select 1 from public.messages e where e.conversation_id = m.conversation_id
                               and (e.created_at, e.id) < (m.created_at, m.id));
  return query
  with targets as (
    select t.uid from public.push_staff_targets('messages.read') as t(uid)
    left join private.staff_chat_prefs p on p.staff_id = t.uid
    left join private.staff_chat_push_log g on g.staff_id = t.uid and g.conversation_id = m.conversation_id
    where t.uid not in (m.buyer_id, m.seller_id)
      and case coalesce(p.alert_mode, 'all')
            when 'off' then false
            when 'new' then first_message
            else g.sent_at is null or g.sent_at < now() - interval '10 minutes' end
  ), logged as (
    insert into private.staff_chat_push_log(staff_id, conversation_id, sent_at)
    select uid, m.conversation_id, now() from targets
    on conflict (staff_id, conversation_id) do update set sent_at = excluded.sent_at
    returning staff_id
  )
  select staff_id from logged;
end $$;

revoke all on function public.staff_chat_inbox(text, int, text, text) from public, anon;
revoke all on function public.staff_chat_thread(uuid, text, timestamptz) from public, anon;
revoke all on function public.staff_chat_reply(uuid, text, text) from public, anon;
revoke all on function public.staff_chat_alerts() from public, anon;
revoke all on function public.set_staff_chat_alerts(text, boolean) from public, anon;
grant execute on function public.staff_chat_inbox(text, int, text, text) to authenticated;
grant execute on function public.staff_chat_thread(uuid, text, timestamptz) to authenticated;
grant execute on function public.staff_chat_reply(uuid, text, text) to authenticated;
grant execute on function public.staff_chat_alerts() to authenticated;
grant execute on function public.set_staff_chat_alerts(text, boolean) to authenticated;
revoke all on function public.push_chat_monitor_targets(uuid) from public, anon, authenticated;
grant execute on function public.push_chat_monitor_targets(uuid) to service_role;
