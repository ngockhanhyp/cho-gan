-- Vai trò và quyền cho đội vận hành Passy.
-- Giữ tương thích: is_passy_owner(), is_moderator(), has_passy_staff_permission()
-- và owner_member_permissions() vẫn tồn tại với cùng ý nghĩa, nhưng đọc từ bảng vai trò mới.
-- Quyền cao nhất chỉ thuộc tài khoản có email trong admin_emails (Chủ sàn gốc); không vai trò nào
-- khác mang quyền đó và không thể bị thu hồi từ giao diện.

create table private.staff_roles (
  key text primary key check (key ~ '^[a-z_]{3,40}$'),
  name text not null,
  description text not null default ''
);
create table private.staff_role_permissions (
  role_key text not null references private.staff_roles(key) on delete cascade,
  permission text not null,
  primary key (role_key, permission)
);
create table private.staff_permissions (
  key text primary key,
  label text not null
);
create table private.staff_permission_grants (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  permission text not null references private.staff_permissions(key),
  granted_by uuid references public.profiles(id) on delete set null,
  granted_at timestamptz not null default now(),
  expires_at timestamptz check (expires_at is null or expires_at > granted_at),
  revoked_at timestamptz,
  revoked_by uuid references public.profiles(id) on delete set null
);
create unique index staff_permission_grants_active on private.staff_permission_grants (user_id, permission) where revoked_at is null;
create table private.staff_assignments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  role_key text not null references private.staff_roles(key),
  granted_by uuid references public.profiles(id) on delete set null,
  granted_at timestamptz not null default now(),
  expires_at timestamptz check (expires_at is null or expires_at > granted_at),
  revoked_at timestamptz,
  revoked_by uuid references public.profiles(id) on delete set null
);
create unique index staff_assignments_active on private.staff_assignments (user_id, role_key) where revoked_at is null;
create index staff_assignments_user on private.staff_assignments (user_id) where revoked_at is null;
create table private.account_suspensions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  reason text not null,
  suspended_by uuid references public.profiles(id) on delete set null,
  suspended_at timestamptz not null default now(),
  lifted_at timestamptz,
  lifted_by uuid references public.profiles(id) on delete set null
);
create unique index account_suspensions_active on private.account_suspensions (user_id) where lifted_at is null;
alter table private.account_suspensions enable row level security;
create table private.staff_audit (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references public.profiles(id) on delete set null,
  member_id uuid references public.profiles(id) on delete set null,
  action text not null,
  before_roles text[] not null default '{}',
  after_roles text[] not null default '{}',
  reason text not null default '',
  created_at timestamptz not null default now()
);
alter table private.staff_roles enable row level security;
alter table private.staff_permissions enable row level security;
alter table private.staff_permission_grants enable row level security;
alter table private.staff_role_permissions enable row level security;
alter table private.staff_assignments enable row level security;
alter table private.staff_audit enable row level security;

insert into private.staff_permissions(key, label) values
  ('listings.moderate','Ẩn, sửa, xóa tin đăng'),('reports.handle','Xử lý báo cáo'),('members.view','Xem thành viên'),
  ('messages.read','Đọc hội thoại (có ghi lý do)'),('consignments.handle','Duyệt và xử lý ký gửi'),
  ('consignments.warehouses','Quản lý điểm tiếp nhận'),('consignments.payout','Xác nhận chi trả ký gửi'),
  ('donations.manage','Điều phối quyên góp'),('data.export','Xem và xuất dữ liệu'),('data.edit','Sửa và xóa dữ liệu'),
  ('data.import','Nhập dữ liệu'),('listings.passy_badge','Đăng tin với nhãn Passy'),
  ('audit.view','Xem nhật ký quản trị'),('staff.manage','Phân quyền nhân sự'),
  ('members.suspend','Khóa và mở khóa tài khoản');

insert into private.staff_roles(key, name, description) values
  ('operations_admin', 'Quản trị viên vận hành', 'Toàn quyền vận hành trừ gán vai trò, nhập dữ liệu và chi trả ký gửi'),
  ('content_moderator', 'Kiểm duyệt nội dung', 'Xử lý báo cáo, ẩn tin, xem thành viên'),
  ('consignment_coordinator', 'Điều phối ký gửi', 'Duyệt ký gửi, quản lý điểm tiếp nhận'),
  ('consignment_accountant', 'Kế toán ký gửi', 'Xử lý ký gửi và xác nhận chi trả'),
  ('donation_coordinator', 'Điều phối quyên góp', 'Điều phối các đợt và yêu cầu quyên góp'),
  ('passy_poster', 'Nhân viên đăng tin Passy', 'Đăng tin với nhãn Passy');

insert into private.staff_role_permissions(role_key, permission) values
  ('operations_admin','listings.moderate'),('operations_admin','reports.handle'),('operations_admin','members.view'),
  ('operations_admin','messages.read'),('operations_admin','consignments.handle'),('operations_admin','consignments.warehouses'),
  ('operations_admin','donations.manage'),('operations_admin','data.export'),('operations_admin','data.edit'),
  ('operations_admin','listings.passy_badge'),('operations_admin','audit.view'),
  ('content_moderator','listings.moderate'),('content_moderator','reports.handle'),('content_moderator','members.view'),
  ('consignment_coordinator','consignments.handle'),('consignment_coordinator','consignments.warehouses'),
  ('consignment_coordinator','listings.passy_badge'),
  ('consignment_accountant','consignments.handle'),('consignment_accountant','consignments.payout'),
  ('consignment_accountant','listings.passy_badge'),
  ('donation_coordinator','donations.manage'),
  ('passy_poster','listings.passy_badge');

-- ---------------------------------------------------------------- kiểm tra quyền
create function private.is_root_owner() returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and exists (
    select 1 from auth.users u join public.admin_emails a on lower(a.email) = lower(u.email)
    where u.id = auth.uid() and u.email_confirmed_at is not null);
$$;

-- Quyền hiệu lực của một thành viên: từ vai trò còn hạn và từ quyền cấp lẻ còn hạn.
create function private.member_permissions(member uuid) returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(distinct permission order by permission), '{}') from (
    select rp.permission from private.staff_assignments a
      join private.staff_role_permissions rp on rp.role_key = a.role_key
      where a.user_id = member and a.revoked_at is null and (a.expires_at is null or a.expires_at > now())
    union
    select g.permission from private.staff_permission_grants g
      where g.user_id = member and g.revoked_at is null and (g.expires_at is null or g.expires_at > now())
  ) x;
$$;

-- Vai trò và quyền lẻ đang giữ, dùng để ghi nhật ký trước/sau (quyền lẻ có tiền tố perm:).
create function private.active_access(member uuid) returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(item order by item), '{}') from (
    select a.role_key item from private.staff_assignments a
      where a.user_id = member and a.revoked_at is null and (a.expires_at is null or a.expires_at > now())
    union all
    select 'perm:' || g.permission from private.staff_permission_grants g
      where g.user_id = member and g.revoked_at is null and (g.expires_at is null or g.expires_at > now())
  ) x;
$$;

create function public.has_permission(permission text) returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and (
    private.is_root_owner()
    or (permission = any(private.member_permissions(auth.uid()))
        and not exists (select 1 from private.account_suspensions s where s.user_id = auth.uid() and s.lifted_at is null)));
$$;

create function public.my_permissions() returns text[]
language sql stable security definer set search_path = '' as $$
  select case
    when auth.uid() is null then '{}'::text[]
    when private.is_root_owner() then (select array_agg(key order by key) from private.staff_permissions)
    else private.member_permissions(auth.uid())
  end;
$$;

-- Lớp tương thích: cùng tên, cùng ý nghĩa. Chủ sàn là tài khoản gốc duy nhất.
create or replace function public.is_passy_owner() returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_root_owner();
$$;
create or replace function public.is_moderator() returns boolean
language sql stable security definer set search_path = '' as $$
  select public.has_permission('listings.moderate');
$$;
create or replace function public.has_passy_staff_permission(permission text) returns boolean
language sql stable security definer set search_path = '' as $$
  select case permission
    when 'reports' then public.has_permission('reports.handle')
    when 'consignments' then public.has_permission('consignments.handle')
    when 'passy_badge' then public.has_permission('listings.passy_badge')
    else false end;
$$;

-- Người được ủy quyền chỉ cấp hoặc thu hồi được quyền mà chính họ đang giữ; riêng
-- quyền phân quyền (staff.manage) chỉ Chủ sàn gốc được cấp, nên không ai leo thang quyền.
create function private.assert_can_delegate(actor uuid, target uuid, wanted text[]) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.has_permission('staff.manage') then
    raise exception 'Không có quyền quản lý nhân sự' using errcode = '42501';
  end if;
  if target = actor then
    raise exception 'Không thể tự thay đổi quyền của chính mình' using errcode = '42501';
  end if;
  if exists (select 1 from auth.users u join public.admin_emails a on lower(a.email) = lower(u.email) where u.id = target) then
    raise exception 'Tài khoản Chủ sàn gốc không thể bị thay đổi quyền' using errcode = '42501';
  end if;
  if not private.is_root_owner() then
    if 'staff.manage' = any(wanted) then
      raise exception 'Chỉ Chủ sàn gốc được cấp quyền phân quyền' using errcode = '42501';
    end if;
    if exists (select 1 from unnest(wanted) w where not (w = any(private.member_permissions(actor)))) then
      raise exception 'Chỉ được cấp hoặc thu hồi quyền mà bạn đang có' using errcode = '42501';
    end if;
  end if;
end $$;

-- ---------------------------------------------------------------- quản lý nhân sự
create function public.staff_roles_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.has_permission('staff.manage') then
    raise exception 'Không có quyền quản lý nhân sự' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'roles', coalesce((select jsonb_agg(jsonb_build_object(
      'key', r.key, 'name', r.name, 'description', r.description,
      'permissions', (select coalesce(jsonb_agg(permission order by permission), '[]') from private.staff_role_permissions where role_key = r.key)
    ) order by r.name) from private.staff_roles r), '[]'),
    'permissions', coalesce((select jsonb_agg(jsonb_build_object('key', key, 'label', label) order by key)
      from private.staff_permissions), '[]'));
end $$;

create function public.staff_members_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.has_permission('staff.manage') then
    raise exception 'Không có quyền quản lý nhân sự' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'user_id', p.id, 'name', p.name, 'email', u.email, 'root_owner', root.is_root,
      'suspended', exists (select 1 from private.account_suspensions s where s.user_id = p.id and s.lifted_at is null),
      'roles', (select coalesce(jsonb_agg(jsonb_build_object('role', a.role_key, 'granted_at', a.granted_at, 'expires_at', a.expires_at)), '[]')
                from private.staff_assignments a where a.user_id = p.id and a.revoked_at is null and (a.expires_at is null or a.expires_at > now())),
      'permissions', (select coalesce(jsonb_agg(jsonb_build_object('permission', g.permission, 'granted_at', g.granted_at, 'expires_at', g.expires_at)), '[]')
                from private.staff_permission_grants g where g.user_id = p.id and g.revoked_at is null and (g.expires_at is null or g.expires_at > now()))
    ) order by root.is_root desc, p.name)
    from public.profiles p
    join auth.users u on u.id = p.id
    cross join lateral (select (exists (select 1 from public.admin_emails e where lower(e.email) = lower(u.email)) and u.email_confirmed_at is not null) is_root) root
    where root.is_root
      or exists (select 1 from private.staff_assignments a where a.user_id = p.id and a.revoked_at is null and (a.expires_at is null or a.expires_at > now()))
      or exists (select 1 from private.staff_permission_grants g where g.user_id = p.id and g.revoked_at is null and (g.expires_at is null or g.expires_at > now()))
  ), '[]');
end $$;

create function public.staff_find_member(term text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.has_permission('staff.manage') then
    raise exception 'Không có quyền quản lý nhân sự' using errcode = '42501';
  end if;
  if length(trim(coalesce(term, ''))) < 3 then return '[]'; end if;
  return coalesce((select jsonb_agg(x) from (
    select jsonb_build_object('user_id', p.id, 'name', p.name, 'email', u.email) x
    from public.profiles p join auth.users u on u.id = p.id
    where p.name ilike '%' || trim(term) || '%' or lower(u.email) = lower(trim(term))
    order by p.name limit 10) s), '[]');
end $$;

create function public.staff_assign_role(member uuid, role_name text, expires timestamptz default null, reason text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  before_access text[];
  wanted text[];
begin
  select coalesce(array_agg(permission), '{}') into wanted from private.staff_role_permissions where role_key = role_name;
  if not exists (select 1 from private.staff_roles where key = role_name) then raise exception 'Vai trò không tồn tại'; end if;
  perform private.assert_can_delegate(actor, member, wanted);
  if length(trim(coalesce(reason, ''))) not between 5 and 300 then raise exception 'Cần ghi lý do (5–300 ký tự)'; end if;
  if expires is not null and expires <= now() then raise exception 'Hạn dùng phải ở tương lai'; end if;
  perform 1 from public.profiles where id = member for update;
  if not found then raise exception 'Không tìm thấy thành viên'; end if;
  before_access := private.active_access(member);
  update private.staff_assignments set revoked_at = now(), revoked_by = actor
    where user_id = member and role_key = role_name and revoked_at is null;
  insert into private.staff_assignments(user_id, role_key, granted_by, expires_at) values (member, role_name, actor, expires);
  insert into private.staff_audit(actor_id, member_id, action, before_roles, after_roles, reason)
    values (actor, member, 'assign:' || role_name, before_access, private.active_access(member), trim(reason));
  insert into public.moderation_log(actor_id, action) values (actor, concat('Gán vai trò ', role_name, ' cho ', member, ' · ', trim(reason)));
  return jsonb_build_object('access', private.active_access(member));
end $$;

create function public.staff_revoke_role(member uuid, role_name text, reason text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  before_access text[];
  wanted text[];
begin
  select coalesce(array_agg(permission), '{}') into wanted from private.staff_role_permissions where role_key = role_name;
  perform private.assert_can_delegate(actor, member, wanted);
  if length(trim(coalesce(reason, ''))) not between 5 and 300 then raise exception 'Cần ghi lý do (5–300 ký tự)'; end if;
  perform 1 from public.profiles where id = member for update;
  before_access := private.active_access(member);
  update private.staff_assignments set revoked_at = now(), revoked_by = actor
    where user_id = member and role_key = role_name and revoked_at is null;
  if not found then raise exception 'Thành viên không giữ vai trò này'; end if;
  insert into private.staff_audit(actor_id, member_id, action, before_roles, after_roles, reason)
    values (actor, member, 'revoke:' || role_name, before_access, private.active_access(member), trim(reason));
  insert into public.moderation_log(actor_id, action) values (actor, concat('Thu hồi vai trò ', role_name, ' của ', member, ' · ', trim(reason)));
  return jsonb_build_object('access', private.active_access(member));
end $$;

-- Cấp lẻ từng quyền (ví dụ chỉ xem báo cáo) không cần qua vai trò.
create function public.staff_grant_permission(member uuid, permission_key text, expires timestamptz default null, reason text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  before_access text[];
begin
  if not exists (select 1 from private.staff_permissions where key = permission_key) then raise exception 'Quyền không tồn tại'; end if;
  perform private.assert_can_delegate(actor, member, array[permission_key]);
  if length(trim(coalesce(reason, ''))) not between 5 and 300 then raise exception 'Cần ghi lý do (5–300 ký tự)'; end if;
  if expires is not null and expires <= now() then raise exception 'Hạn dùng phải ở tương lai'; end if;
  perform 1 from public.profiles where id = member for update;
  if not found then raise exception 'Không tìm thấy thành viên'; end if;
  before_access := private.active_access(member);
  update private.staff_permission_grants set revoked_at = now(), revoked_by = actor
    where user_id = member and permission = permission_key and revoked_at is null;
  insert into private.staff_permission_grants(user_id, permission, granted_by, expires_at) values (member, permission_key, actor, expires);
  insert into private.staff_audit(actor_id, member_id, action, before_roles, after_roles, reason)
    values (actor, member, 'grant:' || permission_key, before_access, private.active_access(member), trim(reason));
  insert into public.moderation_log(actor_id, action) values (actor, concat('Cấp quyền ', permission_key, ' cho ', member, ' · ', trim(reason)));
  return jsonb_build_object('access', private.active_access(member));
end $$;

create function public.staff_revoke_permission(member uuid, permission_key text, reason text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  before_access text[];
begin
  perform private.assert_can_delegate(actor, member, array[permission_key]);
  if length(trim(coalesce(reason, ''))) not between 5 and 300 then raise exception 'Cần ghi lý do (5–300 ký tự)'; end if;
  perform 1 from public.profiles where id = member for update;
  before_access := private.active_access(member);
  update private.staff_permission_grants set revoked_at = now(), revoked_by = actor
    where user_id = member and permission = permission_key and revoked_at is null;
  if not found then raise exception 'Thành viên không được cấp riêng quyền này'; end if;
  insert into private.staff_audit(actor_id, member_id, action, before_roles, after_roles, reason)
    values (actor, member, 'revoke_permission:' || permission_key, before_access, private.active_access(member), trim(reason));
  insert into public.moderation_log(actor_id, action) values (actor, concat('Thu hồi quyền ', permission_key, ' của ', member, ' · ', trim(reason)));
  return jsonb_build_object('access', private.active_access(member));
end $$;

-- Khóa tài khoản: chặn đăng nhập, hủy phiên hiện có và thu mọi quyền nhân sự. Đảo ngược được.
create function public.staff_set_suspension(member uuid, suspend boolean, reason text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
begin
  if not public.has_permission('members.suspend') then
    raise exception 'Không có quyền khóa tài khoản' using errcode = '42501';
  end if;
  if member = actor then raise exception 'Không thể tự khóa tài khoản của mình' using errcode = '42501'; end if;
  if exists (select 1 from auth.users u join public.admin_emails a on lower(a.email) = lower(u.email) where u.id = member) then
    raise exception 'Không thể khóa tài khoản Chủ sàn gốc' using errcode = '42501';
  end if;
  if not private.is_root_owner() and 'staff.manage' = any(private.member_permissions(member)) then
    raise exception 'Chỉ Chủ sàn gốc khóa được tài khoản có quyền phân quyền' using errcode = '42501';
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

create function public.staff_audit_list(page_no integer default 0) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.has_permission('audit.view') then
    raise exception 'Không có quyền xem nhật ký' using errcode = '42501';
  end if;
  if page_no is null or page_no not between 0 and 100000 then raise exception 'Trang không hợp lệ'; end if;
  return coalesce((select jsonb_agg(x) from (
    select jsonb_build_object('id', a.id, 'action', a.action, 'actor', ap.name, 'member', mp.name,
      'before', a.before_roles, 'after', a.after_roles, 'reason', a.reason, 'created_at', a.created_at) x
    from private.staff_audit a
    left join public.profiles ap on ap.id = a.actor_id
    left join public.profiles mp on mp.id = a.member_id
    order by a.created_at desc, a.id limit 50 offset page_no * 50) s), '[]');
end $$;

-- Bản cũ của màn Ủy quyền (ứng dụng đang chạy trên main vẫn gọi): dịch sang vai trò mới.
create or replace function public.owner_member_permissions(member_id uuid, requested text[] default null)
returns text[] language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  roles text[] := private.active_access(member_id);
  wanted text[] := '{}';
  legacy text[] := array['content_moderator', 'consignment_coordinator', 'passy_poster'];
  r text;
begin
  if actor is null or not public.is_passy_owner() then
    raise exception 'Chỉ quản trị viên cấp cao có thể ủy quyền' using errcode = '42501';
  end if;
  if member_id = actor then raise exception 'Không thể tự thay đổi quyền của chính mình' using errcode = '42501'; end if;
  if exists (select 1 from auth.users u join public.admin_emails a on lower(u.email) = lower(a.email)
             where u.id = member_id) then
    raise exception 'Tài khoản này đã có toàn quyền quản trị';
  end if;
  if requested is null then
    return array_remove(array[
      case when 'content_moderator' = any(roles) then 'reports' end,
      case when 'consignment_coordinator' = any(roles) or 'consignment_accountant' = any(roles) then 'consignments' end,
      case when roles && array['content_moderator','consignment_coordinator','consignment_accountant','passy_poster','operations_admin','perm:listings.passy_badge'] then 'passy_badge' end
    ], null);
  end if;
  if cardinality(requested) > 3 or not (requested <@ array['reports', 'consignments', 'passy_badge']::text[]) then
    raise exception 'Quyền ủy quyền không hợp lệ';
  end if;
  perform 1 from public.profiles where id = member_id for update;
  if not found then raise exception 'Không tìm thấy thành viên'; end if;
  if 'reports' = any(requested) then wanted := array_append(wanted, 'content_moderator'); end if;
  if 'consignments' = any(requested) then wanted := array_append(wanted, 'consignment_coordinator'); end if;
  if 'passy_badge' = any(requested) and cardinality(wanted) = 0 then wanted := array_append(wanted, 'passy_poster'); end if;
  foreach r in array legacy loop
    if r = any(roles) and not (r = any(wanted)) then
      update private.staff_assignments set revoked_at = now(), revoked_by = actor
        where user_id = member_id and role_key = r and revoked_at is null;
    elsif r = any(wanted) and not (r = any(roles)) then
      insert into private.staff_assignments(user_id, role_key, granted_by) values (member_id, r, actor);
    end if;
  end loop;
  insert into private.staff_audit(actor_id, member_id, action, before_roles, after_roles, reason)
    values (actor, member_id, 'legacy_permissions', roles, private.active_access(member_id), array_to_string(requested, ','));
  insert into public.moderation_log(actor_id, action) values (actor, concat('Ủy quyền ', member_id, ' · ',
    case when cardinality(requested) = 0 then 'Thu hồi tất cả' else array_to_string(requested, ', ') end));
  return requested;
end $$;

create or replace function public.passy_staff_summary()
returns jsonb language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'owner', public.is_passy_owner(),
    'reports', p.reports,
    'consignments', p.consignments,
    'passy_badge', public.has_permission('listings.passy_badge'),
    'permissions', to_jsonb(public.my_permissions()),
    'pending_reports', case when p.reports then (select count(*) from public.reports where not resolved) else 0 end,
    'pending_consignments', case when p.consignments then (
      select count(*) from public.consignment_requests where status in ('pending', 'reviewing')) else 0 end)
  from (select public.has_permission('reports.handle') reports, public.has_permission('consignments.handle') consignments) p;
$$;

-- ---------------------------------------------------------------- dữ liệu cũ sang vai trò mới
insert into private.staff_assignments(user_id, role_key)
select m.user_id, r from public.moderators m, unnest(array['content_moderator', 'consignment_coordinator']) r
where exists (select 1 from public.profiles p where p.id = m.user_id);
insert into private.staff_assignments(user_id, role_key)
select g.user_id, r from private.passy_staff_grants g,
  lateral (select 'content_moderator' r where 'reports' = any(g.permissions)
    union select 'consignment_coordinator' where 'consignments' = any(g.permissions)
    union select 'passy_poster' where 'passy_badge' = any(g.permissions)
      or g.permissions && array['reports','consignments']) x
on conflict do nothing;

-- Thêm kiểm duyệt viên từ màn dữ liệu cũ vẫn có tác dụng.
create function private.sync_legacy_moderator() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    insert into private.staff_assignments(user_id, role_key, granted_by)
    select new.user_id, r, auth.uid() from unnest(array['content_moderator', 'consignment_coordinator']) r
    on conflict do nothing;
    return new;
  end if;
  update private.staff_assignments set revoked_at = now(), revoked_by = auth.uid()
    where user_id = old.user_id and role_key in ('content_moderator', 'consignment_coordinator') and revoked_at is null;
  return old;
end $$;
create trigger moderators_sync after insert or delete on public.moderators
  for each row execute function private.sync_legacy_moderator();

-- ---------------------------------------------------------------- hàm quản trị đọc quyền chi tiết
do $migrate$
declare
  src text;
  patched text;
  fn regprocedure;
begin
  -- owner_console: quyền theo từng mục
  fn := 'public.owner_console(text,integer,uuid,text,text)'::regprocedure;
  src := pg_get_functiondef(fn);
  patched := replace(src,
$a$ if not exists(select 1 from auth.users u join public.admin_emails a on lower(a.email)=lower(u.email) where u.id=actor and u.email_confirmed_at is not null) then
   raise exception 'Tài khoản chưa có quyền chủ nền tảng' using errcode='42501';
 end if;$a$,
$b$ if actor is null or not public.has_permission(case section
     when 'Tin đăng' then 'listings.moderate' when 'Ẩn tin' then 'listings.moderate' when 'Gỡ ẩn' then 'listings.moderate'
     when 'Thành viên' then 'members.view' when 'Hội thoại' then 'messages.read' when 'Tin nhắn' then 'messages.read'
     when 'Nhật ký' then 'audit.view' else 'staff.manage' end) then
   raise exception 'Tài khoản chưa được cấp quyền cho mục này' using errcode='42501';
 end if;$b$);
  if patched = src then raise exception 'owner_console đã khác bản dự kiến'; end if;
  execute patched;

  -- owner_content_action
  fn := 'public.owner_content_action(text,uuid,jsonb,text)'::regprocedure;
  src := pg_get_functiondef(fn);
  patched := replace(src,
$a$  if not exists(select 1 from auth.users u join public.admin_emails a on lower(a.email)=lower(u.email)
    where u.id=auth.uid() and u.email_confirmed_at is not null) then
    raise exception 'Chỉ chủ nền tảng được thao tác' using errcode='42501';
  end if;$a$,
$b$  if not public.has_permission(case when op='delete_message' then 'messages.read' else 'listings.moderate' end) then
    raise exception 'Tài khoản chưa được cấp quyền thao tác này' using errcode='42501';
  end if;$b$);
  if patched = src then raise exception 'owner_content_action đã khác bản dự kiến'; end if;
  execute patched;

  -- owner_data
  fn := 'public.owner_data(text,text,integer,text,jsonb,jsonb,text,text)'::regprocedure;
  src := pg_get_functiondef(fn);
  patched := replace(src,
$a$  if not exists (
    select 1 from auth.users u join public.admin_emails a on lower(a.email)=lower(u.email)
    where u.id=auth.uid() and u.email_confirmed_at is not null
  ) then
    raise exception 'Chỉ chủ nền tảng được thao tác' using errcode='42501';
  end if;$a$,
$b$  if not public.has_permission(case when operation in ('list','export') then 'data.export'
      when operation = 'add_moderator' then 'staff.manage' else 'data.edit' end) then
    raise exception 'Tài khoản chưa được cấp quyền dữ liệu này' using errcode='42501';
  end if;$b$);
  if patched = src then raise exception 'owner_data đã khác bản dự kiến'; end if;
  execute patched;

  -- owner_export_media
  fn := 'public.owner_export_media(text,uuid[])'::regprocedure;
  src := pg_get_functiondef(fn);
  patched := replace(src,
$a$  if not exists (
    select 1 from auth.users u join public.admin_emails a on lower(a.email)=lower(u.email)
    where u.id=auth.uid() and u.email_confirmed_at is not null
  ) then
    raise exception 'Chỉ chủ nền tảng được thao tác' using errcode='42501';
  end if;$a$,
$b$  if not public.has_permission('data.export') then
    raise exception 'Tài khoản chưa được cấp quyền xuất dữ liệu' using errcode='42501';
  end if;$b$);
  if patched = src then raise exception 'owner_export_media đã khác bản dự kiến'; end if;
  execute patched;

  -- owner_import_listings: quyền nhập dữ liệu
  fn := 'public.owner_import_listings(uuid,jsonb)'::regprocedure;
  src := pg_get_functiondef(fn);
  patched := replace(src, 'if not public.is_passy_owner() then', 'if not public.has_permission(''data.import'') then');
  if patched = src then raise exception 'owner_import_listings đã khác bản dự kiến'; end if;
  execute patched;

  -- owner_listing
  fn := 'public.owner_listing(uuid)'::regprocedure;
  src := pg_get_functiondef(fn);
  patched := replace(src, 'if not public.is_passy_owner() then', 'if not public.has_permission(''listings.moderate'') then');
  if patched = src then raise exception 'owner_listing đã khác bản dự kiến'; end if;
  execute patched;

  -- staff_remove_market_listing
  fn := 'public.staff_remove_market_listing(uuid,text)'::regprocedure;
  src := pg_get_functiondef(fn);
  patched := replace(src, 'not (public.is_moderator() or public.is_passy_owner())', 'not public.has_permission(''listings.moderate'')');
  if patched = src then raise exception 'staff_remove_market_listing đã khác bản dự kiến'; end if;
  execute patched;

  -- chi trả ký gửi và đọc chứng từ chi trả
  fn := 'private.operate_consignment(uuid,text,text,jsonb)'::regprocedure;
  src := pg_get_functiondef(fn);
  patched := replace(src, 'if not public.is_passy_owner() then raise exception ''Chỉ chủ Passy xác nhận chi trả''',
                          'if not public.has_permission(''consignments.payout'') then raise exception ''Chỉ người có quyền chi trả xác nhận chi trả''');
  if patched = src then raise exception 'operate_consignment đã khác bản dự kiến'; end if;
  execute patched;

  fn := 'public.consignment_receipt_log(uuid)'::regprocedure;
  src := pg_get_functiondef(fn);
  patched := replace(src, 'public.is_passy_owner()', 'public.has_permission(''consignments.payout'')');
  if patched = src then raise exception 'consignment_receipt_log đã khác bản dự kiến'; end if;
  execute patched;

  -- quyên góp
  fn := 'private.guard_donation_request()'::regprocedure;
  src := pg_get_functiondef(fn);
  patched := replace(src, 'owner_access boolean := public.is_passy_owner();', 'owner_access boolean := public.has_permission(''donations.manage'');');
  if patched = src then raise exception 'guard_donation_request đã khác bản dự kiến'; end if;
  execute patched;
end
$migrate$;

-- chính sách RLS đọc quyền chi tiết
alter policy consignment_warehouse_owner on public.consignment_warehouses
  using ((select public.has_permission('consignments.warehouses')))
  with check ((select public.has_permission('consignments.warehouses')));
alter policy donation_create_campaign on public.donation_campaigns
  with check ((select public.has_permission('donations.manage')));
alter policy donation_staff_campaigns on public.donation_campaigns
  using ((select public.has_permission('donations.manage')));
alter policy donation_update_campaign on public.donation_campaigns
  using ((select public.has_permission('donations.manage')))
  with check ((select public.has_permission('donations.manage')));
alter policy donation_read_requests on public.donation_requests
  using (donor_id = (select auth.uid()) or (select public.has_permission('donations.manage')));
alter policy donation_update_request on public.donation_requests
  using (donor_id = (select auth.uid()) or (select public.has_permission('donations.manage')))
  with check (donor_id = (select auth.uid()) or (select public.has_permission('donations.manage')));

revoke all on function public.has_permission(text), public.my_permissions(), public.staff_roles_list(),
  public.staff_members_list(), public.staff_find_member(text), public.staff_assign_role(uuid,text,timestamptz,text),
  public.staff_revoke_role(uuid,text,text), public.staff_audit_list(integer),
  public.staff_grant_permission(uuid,text,timestamptz,text), public.staff_revoke_permission(uuid,text,text),
  public.staff_set_suspension(uuid,boolean,text) from public, anon;
grant execute on function public.has_permission(text), public.my_permissions(), public.staff_roles_list(),
  public.staff_members_list(), public.staff_find_member(text), public.staff_assign_role(uuid,text,timestamptz,text),
  public.staff_revoke_role(uuid,text,text), public.staff_audit_list(integer),
  public.staff_grant_permission(uuid,text,timestamptz,text), public.staff_revoke_permission(uuid,text,text),
  public.staff_set_suspension(uuid,boolean,text) to authenticated;
revoke all on function private.is_root_owner(), private.member_permissions(uuid), private.active_access(uuid),
  private.assert_can_delegate(uuid,uuid,text[]), private.sync_legacy_moderator() from public, anon, authenticated;
