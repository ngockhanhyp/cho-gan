-- Danh sách thành viên cho Trung tâm quản trị: kèm email, số tin, lần hoạt động gần nhất, và nhiều cách sắp xếp.
-- Chỉ nhân sự có quyền members.view (kiểm ở máy chủ). Không trả về số điện thoại hay địa chỉ riêng.
create or replace function public.staff_member_list(search_term text default '', sort_key text default 'newest', page_no integer default 0)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  term text := btrim(coalesce(search_term, ''));
begin
  if not public.has_permission('members.view') then
    raise exception 'Không có quyền xem thành viên' using errcode = '42501';
  end if;
  if page_no is null or page_no not between 0 and 100000 then raise exception 'Trang không hợp lệ'; end if;
  if sort_key not in ('newest', 'oldest', 'name_asc', 'name_desc', 'listings', 'active', 'signin', 'email') then
    raise exception 'Cách sắp xếp không hợp lệ';
  end if;
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.ord) from (
      select row_number() over (order by
          case when sort_key = 'newest' then p.created_at end desc nulls last,
          case when sort_key = 'oldest' then p.created_at end asc nulls last,
          case when sort_key = 'name_asc' then p.name collate "vi-x-icu" end asc nulls last,
          case when sort_key = 'name_desc' then p.name collate "vi-x-icu" end desc nulls last,
          case when sort_key = 'listings' then s.listings end desc nulls last,
          case when sort_key = 'active' then s.last_active end desc nulls last,
          case when sort_key = 'signin' then u.last_sign_in_at end desc nulls last,
          case when sort_key = 'email' then lower(u.email) end asc nulls last,
          p.created_at desc, p.id) as ord,
        p.id as row_id, p.name as label, p.area as detail, u.email, p.created_at, u.last_sign_in_at,
        s.listings, s.last_active,
        exists (select 1 from private.account_suspensions a where a.user_id = p.id and a.lifted_at is null) as suspended,
        cardinality(private.active_access(p.id)) > 0 or exists (
          select 1 from public.admin_emails e where lower(e.email) = lower(u.email)) as is_staff,
        case when u.raw_user_meta_data->>'passy_avatar_path' like p.id::text || '/avatar-%'
             then u.raw_user_meta_data->>'passy_avatar_path' end as avatar
      from public.profiles p
      join auth.users u on u.id = p.id
      cross join lateral (select
          (select count(*) from public.listings l where l.owner_id = p.id) as listings,
          greatest(
            (select max(l.created_at) from public.listings l where l.owner_id = p.id),
            (select max(m.created_at) from public.messages m where m.sender_id = p.id),
            (select max(c.created_at) from public.conversations c where c.buyer_id = p.id)) as last_active) s
      where term = '' or p.name ilike '%' || term || '%' or u.email ilike '%' || term || '%'
         or p.area ilike '%' || term || '%' or p.id::text = term
      order by 1
      limit 50 offset page_no * 50) x), '[]'::jsonb);
end $$;

revoke all on function public.staff_member_list(text, text, integer) from public, anon;
grant execute on function public.staff_member_list(text, text, integer) to authenticated;
