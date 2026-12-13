-- Tách quyền xóa khỏi quyền sửa, thêm quyền xóa tài khoản, cho chủ sàn tạo và sửa vai trò,
-- đổi tên vai trò vận hành, thêm tên hiển thị theo vai trò.
-- Quyền xóa không nằm trong vai trò dựng sẵn nào: mặc định chỉ chủ sàn có.

-- ---------------------------------------------------------------- danh mục quyền
update private.staff_permissions set label = 'Ẩn và sửa tin đăng' where key = 'listings.moderate';
update private.staff_permissions set label = 'Sửa dữ liệu' where key = 'data.edit';
insert into private.staff_permissions(key, label) values
  ('listings.delete', 'Xóa tin đăng'),
  ('messages.delete', 'Xóa tin nhắn'),
  ('data.delete', 'Xóa dữ liệu'),
  ('members.delete', 'Xóa tài khoản người dùng')
on conflict (key) do update set label = excluded.label;

-- ---------------------------------------------------------------- vai trò
alter table private.staff_roles add column if not exists is_system boolean not null default false;
update private.staff_roles set is_system = true
  where key in ('operations_admin','content_moderator','consignment_coordinator','consignment_accountant','donation_coordinator','passy_poster');
update private.staff_roles set
  name = 'Quản trị viên cao cấp',
  description = 'Toàn quyền vận hành trừ phân quyền, nhập dữ liệu, chi trả ký gửi, khóa và xóa'
  where key = 'operations_admin';
update private.staff_roles set description = 'Xử lý báo cáo, ẩn và sửa tin, xem thành viên' where key = 'content_moderator';

-- ---------------------------------------------------------------- các hàm kiểm quyền
do $migrate$
declare
  src text; patched text; fn regprocedure;
begin
  fn := 'public.owner_data(text,text,integer,text,jsonb,jsonb,text,text)'::regprocedure;
  src := pg_get_functiondef(fn);
  patched := replace(src,
    $a$when operation = 'add_moderator' then 'staff.manage' else 'data.edit' end)$a$,
    $b$when operation = 'add_moderator' then 'staff.manage' when operation = 'delete' then 'data.delete' else 'data.edit' end)$b$);
  if patched = src then raise exception 'owner_data đã khác bản dự kiến'; end if;
  execute patched;

  fn := 'public.owner_content_action(text,uuid,jsonb,text)'::regprocedure;
  src := pg_get_functiondef(fn);
  patched := replace(src,
    $a$case when op='delete_message' then 'messages.read' else 'listings.moderate' end$a$,
    $b$case when op='delete_message' then 'messages.delete' when op='delete_listing' then 'listings.delete' else 'listings.moderate' end$b$);
  if patched = src then raise exception 'owner_content_action đã khác bản dự kiến'; end if;
  execute patched;

  fn := 'public.staff_remove_market_listing(uuid,text)'::regprocedure;
  src := pg_get_functiondef(fn);
  patched := replace(src, $a$not public.has_permission('listings.moderate')$a$, $b$not public.has_permission('listings.delete')$b$);
  if patched = src then raise exception 'staff_remove_market_listing đã khác bản dự kiến'; end if;
  execute patched;
end
$migrate$;

-- Xóa điểm tiếp nhận (qua API trực tiếp) cần quyền xóa dữ liệu.
drop policy if exists consignment_warehouse_delete_guard on public.consignment_warehouses;
create policy consignment_warehouse_delete_guard on public.consignment_warehouses
  as restrictive for delete to authenticated
  using ((select public.has_permission('data.delete')));

-- ---------------------------------------------------------------- quản lý vai trò (chỉ chủ sàn)
create or replace function public.staff_roles_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.has_permission('staff.manage') then
    raise exception 'Không có quyền quản lý nhân sự' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'roles', coalesce((select jsonb_agg(jsonb_build_object(
      'key', r.key, 'name', r.name, 'description', r.description, 'is_system', r.is_system,
      'holders', (select count(distinct a.user_id) from private.staff_assignments a
                  where a.role_key = r.key and a.revoked_at is null and (a.expires_at is null or a.expires_at > now())),
      'permissions', (select coalesce(jsonb_agg(permission order by permission), '[]') from private.staff_role_permissions where role_key = r.key)
    ) order by r.is_system desc, r.name) from private.staff_roles r), '[]'),
    'permissions', coalesce((select jsonb_agg(jsonb_build_object('key', key, 'label', label) order by key)
      from private.staff_permissions), '[]'));
end $$;

-- Tạo vai trò mới (role_key null) hoặc sửa vai trò có sẵn: tên, mô tả, danh sách quyền.
create or replace function public.staff_role_save(role_key text, role_name text, role_description text,
  role_permissions text[], reason text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  k text := role_key;
  before_perms text[];
  clean text[];
begin
  if not private.is_root_owner() then
    raise exception 'Chỉ Chủ sàn gốc được tạo và sửa vai trò' using errcode = '42501';
  end if;
  if length(trim(coalesce(role_name, ''))) not between 2 and 60 then raise exception 'Tên vai trò dài từ 2 đến 60 ký tự'; end if;
  if length(coalesce(role_description, '')) > 200 then raise exception 'Mô tả tối đa 200 ký tự'; end if;
  if length(trim(coalesce(reason, ''))) not between 5 and 300 then raise exception 'Cần ghi lý do (5–300 ký tự)'; end if;
  select coalesce(array_agg(distinct p order by p), '{}') into clean from unnest(coalesce(role_permissions, '{}')) p;
  if exists (select 1 from unnest(clean) p where not exists (select 1 from private.staff_permissions s where s.key = p)) then
    raise exception 'Có quyền không tồn tại trong danh sách';
  end if;
  if k is null or k = '' then
    k := 'custom_' || translate(substr(md5(random()::text || clock_timestamp()::text), 1, 10), '0123456789', 'ghijklmnop');
    insert into private.staff_roles(key, name, description) values (k, trim(role_name), coalesce(trim(role_description), ''));
    before_perms := '{}';
  else
    if not exists (select 1 from private.staff_roles sr where sr.key = k) then raise exception 'Vai trò không tồn tại'; end if;
    select coalesce(array_agg(rp.permission order by rp.permission), '{}') into before_perms from private.staff_role_permissions rp where rp.role_key = k;
    update private.staff_roles set name = trim(role_name), description = coalesce(trim(role_description), '') where key = k;
    delete from private.staff_role_permissions rp where rp.role_key = k;
  end if;
  insert into private.staff_role_permissions(role_key, permission) select k, p from unnest(clean) p;
  insert into private.staff_audit(actor_id, member_id, action, before_roles, after_roles, reason)
    values (actor, null, 'role:' || k, before_perms, clean, trim(reason));
  insert into public.moderation_log(actor_id, action)
    values (actor, concat('Lưu vai trò ', trim(role_name), ' · ', trim(reason)));
  return jsonb_build_object('key', k);
end $$;

-- Xóa vai trò tự tạo (vai trò dựng sẵn chỉ sửa được, không xóa) khi không còn ai giữ.
create or replace function public.staff_role_delete(role_key text, reason text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  before_perms text[];
  rec private.staff_roles;
begin
  if not private.is_root_owner() then
    raise exception 'Chỉ Chủ sàn gốc được xóa vai trò' using errcode = '42501';
  end if;
  select * into rec from private.staff_roles sr where sr.key = staff_role_delete.role_key;
  if not found then raise exception 'Vai trò không tồn tại'; end if;
  if rec.is_system then raise exception 'Vai trò dựng sẵn không xóa được, chỉ sửa được'; end if;
  if length(trim(coalesce(reason, ''))) not between 5 and 300 then raise exception 'Cần ghi lý do (5–300 ký tự)'; end if;
  if exists (select 1 from private.staff_assignments a where a.role_key = staff_role_delete.role_key
             and a.revoked_at is null and (a.expires_at is null or a.expires_at > now())) then
    raise exception 'Vai trò đang có người giữ, hãy thu hồi trước khi xóa';
  end if;
  select coalesce(array_agg(rp.permission order by rp.permission), '{}') into before_perms from private.staff_role_permissions rp where rp.role_key = staff_role_delete.role_key;
  delete from private.staff_assignments sa where sa.role_key = staff_role_delete.role_key;
  delete from private.staff_roles sr where sr.key = staff_role_delete.role_key;
  insert into private.staff_audit(actor_id, member_id, action, before_roles, after_roles, reason)
    values (actor, null, 'role_delete:' || role_key, before_perms, '{}', trim(reason));
  insert into public.moderation_log(actor_id, action)
    values (actor, concat('Xóa vai trò ', rec.name, ' · ', trim(reason)));
  return jsonb_build_object('deleted', true);
end $$;

-- ---------------------------------------------------------------- tên hiển thị theo vai trò
create or replace function public.my_staff_title() returns text
language plpgsql stable security definer set search_path = '' as $$
declare names text[];
begin
  if auth.uid() is null then return null; end if;
  if private.is_root_owner() then return 'Quản trị viên cấp cao'; end if;
  select coalesce(array_agg(r.name order by a.granted_at), '{}') into names
    from private.staff_assignments a join private.staff_roles r on r.key = a.role_key
    where a.user_id = auth.uid() and a.revoked_at is null and (a.expires_at is null or a.expires_at > now());
  if cardinality(names) = 0 then
    return case when cardinality(private.member_permissions(auth.uid())) > 0 then 'Nhân sự Passy' else null end;
  end if;
  return names[1] || case when cardinality(names) > 1 then ' +' || (cardinality(names) - 1) else '' end;
end $$;

-- ---------------------------------------------------------------- xóa tài khoản
create table if not exists private.account_deletions (
  id bigserial primary key,
  user_id uuid not null,
  email text,
  name text,
  mode text not null,
  reason text not null,
  deleted_by uuid,
  deleted_at timestamptz not null default now()
);
alter table private.account_deletions enable row level security;
revoke all on private.account_deletions from public, anon, authenticated;

-- Xóa hẳn nếu tài khoản chưa có dữ liệu liên quan; nếu đã có tin, tin nhắn... thì ẩn danh hóa:
-- đổi tên, ẩn tin, gỡ liên kết đăng nhập, khóa vĩnh viễn (giữ lịch sử giao dịch cho người còn lại).
create or replace function public.staff_delete_account(member uuid, reason text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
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
  end;

  insert into private.account_deletions(user_id, email, name, mode, reason, deleted_by)
    values (member, u.email, u.name, mode, trim(reason), actor);
  insert into private.staff_audit(actor_id, member_id, action, before_roles, after_roles, reason)
    values (actor, case when mode = 'anonymized' then member else null end, 'delete_account:' || mode, '{}', '{}', trim(reason));
  insert into public.moderation_log(actor_id, action)
    values (actor, concat('Xóa tài khoản ', coalesce(u.name, member::text), ' (', mode, ') · ', trim(reason)));
  return jsonb_build_object('mode', mode);
end $$;

revoke all on function public.staff_role_save(text,text,text,text[],text), public.staff_role_delete(text,text),
  public.my_staff_title(), public.staff_delete_account(uuid,text) from public, anon;
grant execute on function public.staff_role_save(text,text,text,text[],text), public.staff_role_delete(text,text),
  public.my_staff_title(), public.staff_delete_account(uuid,text) to authenticated;
