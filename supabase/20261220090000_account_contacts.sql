-- Keep phone numbers and saved addresses out of the sign-in profile, 20/12/2026.
-- They used to live in auth.users.raw_user_meta_data, which travels inside every
-- sign-in token. Now they are in a private table reached only through two
-- functions for the signed-in person. Step 1 and 2 of docs/user-metadata-cleanup.md.

create table if not exists private.account_contacts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  phone text not null default '' check (length(phone) <= 20),
  places jsonb not null default '[]'::jsonb
    check (jsonb_typeof(places) = 'array' and jsonb_array_length(places) <= 10
           and octet_length(places::text) <= 20000),
  default_place text check (default_place is null or length(default_place) <= 64),
  updated_at timestamptz not null default now()
);
alter table private.account_contacts enable row level security;
revoke all on private.account_contacts from public, anon, authenticated;

-- The signed-in person's phone and addresses, or null if none were saved yet.
create or replace function public.my_contact()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('phone', c.phone, 'places', c.places, 'default_place', c.default_place)
  from private.account_contacts c
  where c.user_id = auth.uid()
$$;

create or replace function public.save_my_contact(phone text, places jsonb, default_place text)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'Bạn cần đăng nhập' using errcode = '42501'; end if;
  if coalesce(phone, '') !~ '^\+?[0-9]{0,15}$' then
    raise exception 'Số điện thoại không hợp lệ' using errcode = '22023';
  end if;
  if jsonb_typeof(coalesce(places, '[]'::jsonb)) <> 'array' then
    raise exception 'Danh sách địa chỉ không hợp lệ' using errcode = '22023';
  end if;
  insert into private.account_contacts(user_id, phone, places, default_place, updated_at)
  values (me, coalesce(phone, ''), coalesce(places, '[]'::jsonb), nullif(default_place, ''), now())
  on conflict (user_id) do update set phone = excluded.phone, places = excluded.places,
    default_place = excluded.default_place, updated_at = now();
end;
$$;

revoke execute on function public.my_contact() from public, anon;
revoke execute on function public.save_my_contact(text, jsonb, text) from public, anon;
grant execute on function public.my_contact() to authenticated;
grant execute on function public.save_my_contact(text, jsonb, text) to authenticated;

-- Copy what is already saved. Accounts from before the address book kept a
-- single home/work place; those become entries with the same ids the app uses.
insert into private.account_contacts(user_id, phone, places, default_place)
select u.id,
  left(coalesce(m->>'passy_contact_phone', ''), 20),
  case
    when jsonb_typeof(m->'passy_places') = 'array' then m->'passy_places'
    else (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'label', s.label, 'place', m->('passy_place_' || s.id))), '[]'::jsonb)
          from (values ('home', 'Nhà'), ('work', 'Cơ quan')) s(id, label)
          where jsonb_typeof(m->('passy_place_' || s.id)) = 'object')
  end,
  coalesce(m->>'passy_default_place',
    case when jsonb_typeof(m->'passy_places') = 'array' then null else 'home' end)
from auth.users u
cross join lateral (select coalesce(u.raw_user_meta_data, '{}'::jsonb) as m) meta
where m ?| array['passy_contact_phone', 'passy_places', 'passy_default_place', 'passy_place_home', 'passy_place_work']
on conflict (user_id) do nothing;

-- When an account is anonymised instead of deleted, also drop its map points.
create or replace function private.forget_member_places(member uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from private.account_contacts where user_id = member;
  delete from private.stage_map_places where seller = member;
  if to_regclass('private.recovered_map_pins') is not null then
    execute 'delete from private.recovered_map_pins where seller = $1' using member;
  end if;
  if to_regclass('private.restored_registered_locations') is not null then
    execute 'delete from private.restored_registered_locations where seller = $1' using member;
  end if;
end;
$$;
revoke execute on function private.forget_member_places(uuid) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.delete_my_account()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  me uuid := auth.uid();
  u record;
  mode text;
begin
  if me is null then raise exception 'Bạn cần đăng nhập' using errcode = '42501'; end if;
  if exists (select 1 from auth.users x join public.admin_emails a on lower(a.email) = lower(x.email) where x.id = me) then
    raise exception 'Tài khoản Chủ sàn gốc không tự xóa được' using errcode = '42501';
  end if;
  if cardinality(private.active_access(me)) > 0 then
    raise exception 'Tài khoản đang giữ vai trò nhân sự. Hãy nhờ quản trị viên thu hồi vai trò trước khi xóa.' using errcode = '42501';
  end if;
  select au.id, au.email, p.name into u from auth.users au left join public.profiles p on p.id = au.id where au.id = me;
  if not found then raise exception 'Không tìm thấy tài khoản'; end if;

  delete from public.push_subscriptions where user_id = me;
  begin
    delete from auth.users where id = me;
    mode := 'deleted';
  exception when foreign_key_violation then
    mode := 'anonymized';
    update public.listings set status = 'hidden', moderated = true where owner_id = me;
    update public.profiles set name = 'Tài khoản đã xóa', area = '' where id = me;
    update auth.users set email = 'deleted+' || me::text || '@invalid.local', phone = null,
      raw_user_meta_data = '{}'::jsonb, banned_until = 'infinity' where id = me;
    delete from auth.identities where user_id = me;
    delete from auth.refresh_tokens where user_id::text = me::text;
    delete from auth.sessions where user_id = me;
    perform private.forget_member_places(me);
  end;

  insert into private.account_deletions(user_id, email, name, mode, reason, deleted_by)
    values (me, u.email, u.name, mode, 'Người dùng tự xóa tài khoản', me);
  return jsonb_build_object('mode', mode);
end $function$
;

CREATE OR REPLACE FUNCTION public.staff_delete_account(member uuid, reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid := auth.uid();
  u record;
  mode text;
begin
  if not public.has_permission('members.delete') then
    raise exception 'Không có quyền xóa tài khoản' using errcode = '42501';
  end if;
  if member = actor then raise exception 'Không thể tự xóa tài khoản của mình' using errcode = '42501'; end if;
  if exists (select 1 from auth.users x join public.admin_emails a on lower(a.email) = lower(x.email) where x.id = member) then
    raise exception 'Không thể xóa tài khoản Chủ sàn gốc' using errcode = '42501';
  end if;
  if length(trim(coalesce(reason, ''))) not between 5 and 300 then raise exception 'Cần ghi lý do (5–300 ký tự)'; end if;
  if cardinality(private.active_access(member)) > 0 then
    raise exception 'Tài khoản này đang giữ vai trò hoặc quyền nhân sự, hãy thu hồi trước khi xóa';
  end if;
  select au.id, au.email, p.name into u from auth.users au left join public.profiles p on p.id = au.id where au.id = member;
  if not found then raise exception 'Không tìm thấy tài khoản'; end if;

  begin
    delete from auth.users where id = member;
    mode := 'deleted';
  exception when foreign_key_violation then
    mode := 'anonymized';
    update public.listings set status = 'hidden', moderated = true where owner_id = member;
    update public.profiles set name = 'Tài khoản đã xóa', area = '' where id = member;
    update auth.users set email = 'deleted+' || member::text || '@invalid.local', phone = null,
      raw_user_meta_data = '{}'::jsonb, banned_until = 'infinity' where id = member;
    delete from auth.identities where user_id = member;
    delete from auth.refresh_tokens where user_id::text = member::text;
    delete from auth.sessions where user_id = member;
    perform private.forget_member_places(member);
  end;

  insert into private.account_deletions(user_id, email, name, mode, reason, deleted_by)
    values (member, u.email, u.name, mode, trim(reason), actor);
  insert into private.staff_audit(actor_id, member_id, action, before_roles, after_roles, reason)
    values (actor, case when mode = 'anonymized' then member else null end, 'delete_account:' || mode, '{}', '{}', trim(reason));
  insert into public.moderation_log(actor_id, action)
    values (actor, concat('Xóa tài khoản ', coalesce(u.name, member::text), ' (', mode, ') · ', trim(reason)));
  return jsonb_build_object('mode', mode);
end $function$
;

-- Functions that only signed-in people use do not need to be callable by guests.
-- (is_moderator and stage_map_pins stay open: guest listing reads use them.)
revoke execute on function public.create_apartment_community(text, text) from public, anon;
revoke execute on function public.create_community(text) from public, anon;
revoke execute on function public.join_community(text) from public, anon;
revoke execute on function public.leave_review(uuid, integer, text) from public, anon;
revoke execute on function public.propose_meeting(uuid, text, timestamptz) from public, anon;
revoke execute on function public.respond_meeting(uuid, text) from public, anon;
revoke execute on function public.resolve_report(uuid, boolean) from public, anon;
revoke execute on function public.can_contact(uuid, uuid) from public, anon;
revoke execute on function public.is_member(uuid) from public, anon;
revoke execute on function public.close_listing_appointments() from public, anon, authenticated;
grant execute on function public.create_apartment_community(text, text) to authenticated;
grant execute on function public.create_community(text) to authenticated;
grant execute on function public.join_community(text) to authenticated;
grant execute on function public.leave_review(uuid, integer, text) to authenticated;
grant execute on function public.propose_meeting(uuid, text, timestamptz) to authenticated;
grant execute on function public.respond_meeting(uuid, text) to authenticated;
grant execute on function public.resolve_report(uuid, boolean) to authenticated;
grant execute on function public.can_contact(uuid, uuid) to authenticated;
grant execute on function public.is_member(uuid) to authenticated;
