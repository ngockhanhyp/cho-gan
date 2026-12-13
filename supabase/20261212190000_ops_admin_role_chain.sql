-- Quản trị viên cao cấp: chi trả ký gửi, gán được vai trò Quản trị viên cao cấp cho người khác,
-- nhưng người đã giữ quyền phân quyền thì chỉ chủ sàn gốc mới sửa hoặc thu hồi được.
insert into private.staff_role_permissions(role_key, permission)
values ('operations_admin', 'consignments.payout') on conflict do nothing;

do $$
declare src text; patched text;
begin
  -- 1. Không ai ngoài chủ sàn gốc được thay đổi quyền của người đang giữ quyền phân quyền.
  src := pg_get_functiondef('private.assert_can_delegate(uuid,uuid,text[])'::regprocedure);
  patched := replace(src, '  if not private.is_root_owner() then
    if ''staff.manage'' = any(wanted) then',
'  if not private.is_root_owner() then
    if ''staff.manage'' = any(private.member_permissions(target)) then
      raise exception ''Chỉ Chủ sàn gốc được thay đổi quyền của Quản trị viên cao cấp'' using errcode = ''42501'';
    end if;
    if ''staff.manage'' = any(wanted) then');
  if patched = src then raise exception 'assert_can_delegate đã khác bản dự kiến'; end if;
  execute patched;

  -- 2. Gán vai trò Quản trị viên cao cấp: được phép dù vai trò có quyền phân quyền.
  src := pg_get_functiondef('public.staff_assign_role(uuid,text,timestamptz,text)'::regprocedure);
  patched := replace(src, 'perform private.assert_can_delegate(actor, member, wanted);',
    'perform private.assert_can_delegate(actor, member,
    case when role_name = ''operations_admin'' then array_remove(wanted, ''staff.manage'') else wanted end);');
  if patched = src then raise exception 'staff_assign_role đã khác bản dự kiến'; end if;
  execute patched;
end $$;

update private.staff_roles set description = 'Vận hành toàn sàn: kiểm duyệt, ký gửi và chi trả, quyên góp, dữ liệu, phân vai trò cho người khác (không thu hồi được người đã giữ vai trò này)'
where key = 'operations_admin';
