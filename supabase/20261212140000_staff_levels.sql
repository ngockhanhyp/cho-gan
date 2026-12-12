-- Cấp bậc quản trị: cấp 0 = chủ sàn gốc, cấp 1–4 do chủ sàn xếp.
-- Mỗi cấp chỉ quản lý (cấp quyền, thu hồi, xếp cấp, khóa) được người ở cấp thấp hơn mình
-- (số lớn hơn), và chỉ cấp được quyền mình đang giữ. Quyền phân quyền (staff.manage)
-- chỉ dành cho cấp 1–3 vì cấp 4 không còn cấp nào bên dưới.

create table if not exists private.staff_levels (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  level smallint not null check (level between 1 and 4),
  set_by uuid,
  updated_at timestamptz not null default now()
);
alter table private.staff_levels enable row level security;
revoke all on private.staff_levels from public, anon, authenticated;

-- 0 = chủ sàn gốc; 1–4 = cấp đã xếp; 5 = chưa xếp cấp (thấp nhất).
create or replace function private.staff_level_of(member uuid) returns int
language sql stable security definer set search_path = '' as $$
  select case
    when exists (select 1 from auth.users u join public.admin_emails a on lower(a.email) = lower(u.email)
                 where u.id = member and u.email_confirmed_at is not null) then 0
    else coalesce((select level::int from private.staff_levels where user_id = member), 5)
  end
$$;

create or replace function public.my_staff_level() returns int
language sql stable security definer set search_path = '' as $$
  select case when auth.uid() is null then null else private.staff_level_of(auth.uid()) end
$$;

create or replace function private.assert_can_delegate(actor uuid, target uuid, wanted text[]) returns void
language plpgsql stable security definer set search_path = '' as $$
declare my_level int; target_level int;
begin
  if not public.has_permission('staff.manage') then
    raise exception 'Không có quyền quản lý nhân sự' using errcode = '42501';
  end if;
  if target = actor then
    raise exception 'Không thể tự thay đổi quyền của chính mình' using errcode = '42501';
  end if;
  target_level := private.staff_level_of(target);
  if target_level = 0 then
    raise exception 'Tài khoản Chủ sàn gốc không thể bị thay đổi quyền' using errcode = '42501';
  end if;
  my_level := private.staff_level_of(actor);
  if my_level > 0 then
    if my_level >= 5 then
      raise exception 'Bạn cần được xếp cấp quản trị trước khi phân quyền' using errcode = '42501';
    end if;
    if target_level <= my_level then
      raise exception 'Chỉ quản lý được người ở cấp thấp hơn bạn' using errcode = '42501';
    end if;
    if exists (select 1 from unnest(wanted) w where not (w = any(private.member_permissions(actor)))) then
      raise exception 'Chỉ được cấp hoặc thu hồi quyền mà bạn đang có' using errcode = '42501';
    end if;
  end if;
  if 'staff.manage' = any(wanted) and target_level >= 4 then
    raise exception 'Quyền phân quyền chỉ dành cho quản trị viên cấp 1 đến 3. Hãy xếp cấp trước.' using errcode = '42501';
  end if;
end $$;

create or replace function public.staff_set_level(member uuid, new_level int, reason text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  my_level int; old_level int;
begin
  if not public.has_permission('staff.manage') then
    raise exception 'Không có quyền quản lý nhân sự' using errcode = '42501';
  end if;
  if member = actor then raise exception 'Không thể tự đổi cấp của chính mình' using errcode = '42501'; end if;
  if new_level is not null and new_level not between 1 and 4 then raise exception 'Cấp bậc phải từ 1 đến 4'; end if;
  if length(trim(coalesce(reason, ''))) not between 5 and 300 then raise exception 'Cần ghi lý do (5–300 ký tự)'; end if;
  old_level := private.staff_level_of(member);
  if old_level = 0 then raise exception 'Không thể đổi cấp của Chủ sàn gốc' using errcode = '42501'; end if;
  my_level := private.staff_level_of(actor);
  if my_level > 0 then
    if my_level >= 5 then raise exception 'Bạn cần được xếp cấp quản trị trước' using errcode = '42501'; end if;
    if old_level <= my_level then raise exception 'Chỉ quản lý được người ở cấp thấp hơn bạn' using errcode = '42501'; end if;
    if new_level is not null and new_level <= my_level then
      raise exception 'Chỉ xếp được người xuống cấp thấp hơn cấp của bạn' using errcode = '42501';
    end if;
  end if;
  if (new_level is null or new_level >= 4) and 'staff.manage' = any(private.member_permissions(member)) then
    raise exception 'Người này đang giữ quyền phân quyền, hãy thu hồi quyền đó trước khi hạ xuống cấp 4 hoặc bỏ cấp.';
  end if;
  perform 1 from public.profiles where id = member for update;
  if not found then raise exception 'Không tìm thấy thành viên'; end if;
  if new_level is null then
    delete from private.staff_levels where user_id = member;
  else
    insert into private.staff_levels(user_id, level, set_by) values (member, new_level, actor)
      on conflict (user_id) do update set level = excluded.level, set_by = excluded.set_by, updated_at = now();
  end if;
  insert into private.staff_audit(actor_id, member_id, action, before_roles, after_roles, reason)
    values (actor, member, 'level', array['cấp ' || case when old_level = 5 then 'chưa xếp' else old_level::text end],
            array['cấp ' || coalesce(new_level::text, 'chưa xếp')], trim(reason));
  insert into public.moderation_log(actor_id, action)
    values (actor, concat('Xếp cấp ', coalesce(new_level::text, 'chưa xếp'), ' cho ', member, ' · ', trim(reason)));
  return jsonb_build_object('level', new_level);
end $$;

-- Danh sách nhân sự: chủ sàn thấy tất cả; người khác chỉ thấy bản thân và những người dưới cấp mình.
create or replace function public.staff_members_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare my_level int := private.staff_level_of(auth.uid());
begin
  if not public.has_permission('staff.manage') then
    raise exception 'Không có quyền quản lý nhân sự' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'user_id', p.id, 'name', p.name, 'email', u.email, 'root_owner', root.is_root,
      'level', private.staff_level_of(p.id),
      'can_manage', (p.id <> auth.uid() and not root.is_root and (my_level = 0 or private.staff_level_of(p.id) > my_level)),
      'suspended', exists (select 1 from private.account_suspensions s where s.user_id = p.id and s.lifted_at is null),
      'roles', (select coalesce(jsonb_agg(jsonb_build_object('role', a.role_key, 'granted_at', a.granted_at, 'expires_at', a.expires_at)), '[]')
                from private.staff_assignments a where a.user_id = p.id and a.revoked_at is null and (a.expires_at is null or a.expires_at > now())),
      'permissions', (select coalesce(jsonb_agg(jsonb_build_object('permission', g.permission, 'granted_at', g.granted_at, 'expires_at', g.expires_at)), '[]')
                from private.staff_permission_grants g where g.user_id = p.id and g.revoked_at is null and (g.expires_at is null or g.expires_at > now()))
    ) order by private.staff_level_of(p.id), p.name)
    from public.profiles p
    join auth.users u on u.id = p.id
    cross join lateral (select (exists (select 1 from public.admin_emails e where lower(e.email) = lower(u.email)) and u.email_confirmed_at is not null) is_root) root
    where (root.is_root
        or exists (select 1 from private.staff_levels l where l.user_id = p.id)
        or exists (select 1 from private.staff_assignments a where a.user_id = p.id and a.revoked_at is null and (a.expires_at is null or a.expires_at > now()))
        or exists (select 1 from private.staff_permission_grants g where g.user_id = p.id and g.revoked_at is null and (g.expires_at is null or g.expires_at > now())))
      and (my_level = 0 or p.id = auth.uid() or private.staff_level_of(p.id) > my_level)
  ), '[]');
end $$;

-- Khóa tài khoản theo cấp bậc: chỉ khóa được người ở cấp thấp hơn mình.
create or replace function public.staff_set_suspension(member uuid, suspend boolean, reason text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  my_level int; target_level int;
begin
  if not public.has_permission('members.suspend') then
    raise exception 'Không có quyền khóa tài khoản' using errcode = '42501';
  end if;
  if member = actor then raise exception 'Không thể tự khóa tài khoản của mình' using errcode = '42501'; end if;
  target_level := private.staff_level_of(member);
  if target_level = 0 then
    raise exception 'Không thể khóa tài khoản Chủ sàn gốc' using errcode = '42501';
  end if;
  my_level := private.staff_level_of(actor);
  if my_level > 0 and target_level <= my_level then
    raise exception 'Chỉ khóa được tài khoản ở cấp thấp hơn bạn' using errcode = '42501';
  end if;
  if length(trim(coalesce(reason, ''))) not between 5 and 300 then raise exception 'Cần ghi lý do (5–300 ký tự)'; end if;
  perform 1 from public.profiles where id = member for update;
  if not found then raise exception 'Không tìm thấy thành viên'; end if;
  if suspend then
    insert into private.account_suspensions(user_id, reason, suspended_by) values (member, trim(reason), actor);
    update auth.users set banned_until = 'infinity' where id = member;
    delete from auth.refresh_tokens where user_id::text = member::text;
    delete from auth.sessions where user_id = member;
  else
    update private.account_suspensions set lifted_at = now(), lifted_by = actor where user_id = member and lifted_at is null;
    if not found then raise exception 'Tài khoản không bị khóa'; end if;
    update auth.users set banned_until = null where id = member;
  end if;
  insert into private.staff_audit(actor_id, member_id, action, before_roles, after_roles, reason)
    values (actor, member, case when suspend then 'suspend' else 'unsuspend' end, '{}', '{}', trim(reason));
  insert into public.moderation_log(actor_id, action)
    values (actor, concat(case when suspend then 'Khóa tài khoản ' else 'Mở khóa tài khoản ' end, member, ' · ', trim(reason)));
  return jsonb_build_object('suspended', suspend);
end $$;

revoke all on function public.staff_set_level(uuid,int,text), public.my_staff_level() from public, anon;
grant execute on function public.staff_set_level(uuid,int,text), public.my_staff_level() to authenticated;
revoke all on function private.staff_level_of(uuid) from public, anon, authenticated;
