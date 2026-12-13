-- Xem thành viên và hội thoại có ảnh, thống kê và tin đăng liên quan (chỉ đọc, kiểm quyền ở máy chủ).
create or replace function public.staff_member_avatars(ids uuid[])
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not (public.has_permission('members.view') or public.has_permission('messages.read')) then
    raise exception 'Không có quyền xem thành viên' using errcode = '42501';
  end if;
  if coalesce(cardinality(ids), 0) > 100 then raise exception 'Tối đa 100 thành viên mỗi lần'; end if;
  return coalesce((
    select jsonb_object_agg(u.id::text, jsonb_build_object(
      'avatar', case when u.raw_user_meta_data->>'passy_avatar_path' like u.id::text || '/avatar-%'
                     then u.raw_user_meta_data->>'passy_avatar_path' end,
      'suspended', exists (select 1 from private.account_suspensions s where s.user_id = u.id and s.lifted_at is null)))
    from auth.users u where u.id = any(ids)), '{}'::jsonb);
end $$;

create or replace function public.staff_member_profile(member uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare r jsonb;
begin
  if not public.has_permission('members.view') then
    raise exception 'Không có quyền xem thành viên' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'id', p.id, 'name', p.name, 'area', p.area, 'joined_at', p.created_at,
    'avatar', case when u.raw_user_meta_data->>'passy_avatar_path' like p.id::text || '/avatar-%'
                   then u.raw_user_meta_data->>'passy_avatar_path' end,
    'suspended', (select jsonb_build_object('reason', s.reason, 'since', s.suspended_at)
                  from private.account_suspensions s where s.user_id = p.id and s.lifted_at is null),
    'is_staff', (cardinality(private.active_access(p.id)) > 0),
    'listings_total', (select count(*) from public.listings l where l.owner_id = p.id),
    'listings_active', (select count(*) from public.listings l where l.owner_id = p.id and l.status in ('available','reserved') and not l.moderated),
    'listings_hidden', (select count(*) from public.listings l where l.owner_id = p.id and (l.status = 'hidden' or l.moderated)),
    'chats_as_buyer', (select count(*) from public.conversations c where c.buyer_id = p.id),
    'chats_as_seller', (select count(*) from public.conversations c where c.seller_id = p.id),
    'reports_received', (select count(*) from public.reports r join public.listings l on l.id = r.listing_id where l.owner_id = p.id),
    'reviews_count', (select count(*) from public.reviews v where v.reviewee_id = p.id),
    'reviews_avg', (select round(avg(v.rating)::numeric, 1) from public.reviews v where v.reviewee_id = p.id),
    'recent_listings', coalesce((select jsonb_agg(x) from (
        select l.id, l.title, l.price, l.status, l.moderated, l.image_path, l.created_at
        from public.listings l where l.owner_id = p.id order by l.created_at desc limit 12) x), '[]'::jsonb)
  ) into r
  from public.profiles p join auth.users u on u.id = p.id where p.id = member;
  if r is null then raise exception 'Không tìm thấy thành viên'; end if;
  return r;
end $$;

create or replace function public.staff_conversation_overview(ids uuid[])
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.has_permission('messages.read') then
    raise exception 'Không có quyền xem hội thoại' using errcode = '42501';
  end if;
  if coalesce(cardinality(ids), 0) > 100 then raise exception 'Tối đa 100 hội thoại mỗi lần'; end if;
  return coalesce((
    select jsonb_object_agg(c.id::text, jsonb_build_object(
      'listing', jsonb_build_object('id', l.id, 'title', l.title, 'price', l.price, 'status', l.status,
                                    'moderated', l.moderated, 'image_path', l.image_path),
      'buyer', jsonb_build_object('id', b.id, 'name', b.name,
        'avatar', case when bu.raw_user_meta_data->>'passy_avatar_path' like b.id::text || '/avatar-%' then bu.raw_user_meta_data->>'passy_avatar_path' end),
      'seller', jsonb_build_object('id', s.id, 'name', s.name,
        'avatar', case when su.raw_user_meta_data->>'passy_avatar_path' like s.id::text || '/avatar-%' then su.raw_user_meta_data->>'passy_avatar_path' end),
      'message_count', (select count(*) from public.messages m where m.conversation_id = c.id),
      'last_message_at', (select max(m.created_at) from public.messages m where m.conversation_id = c.id),
      'created_at', c.created_at))
    from public.conversations c
    join public.listings l on l.id = c.listing_id
    join public.profiles b on b.id = c.buyer_id join auth.users bu on bu.id = b.id
    join public.profiles s on s.id = c.seller_id join auth.users su on su.id = s.id
    where c.id = any(ids)), '{}'::jsonb);
end $$;

revoke all on function public.staff_member_avatars(uuid[]), public.staff_member_profile(uuid), public.staff_conversation_overview(uuid[]) from public, anon;
grant execute on function public.staff_member_avatars(uuid[]), public.staff_member_profile(uuid), public.staff_conversation_overview(uuid[]) to authenticated;
