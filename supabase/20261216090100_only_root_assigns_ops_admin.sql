-- Sửa lỗ hổng từ 20261212190000: Quản trị viên cao cấp gán được vai trò Quản trị viên
-- cao cấp cho bất kỳ ai, trong khi chỉ Chủ sàn gốc thu hồi được. Một tài khoản quản trị
-- bị lộ có thể tạo thêm nhiều quản trị viên mà chính nó cũng không gỡ được.
-- Từ nay chỉ Chủ sàn gốc gán vai trò này (giống cách các sàn lớn giữ quyền cấp cao nhất).
do $$
declare src text; patched text;
begin
  src := pg_get_functiondef('public.staff_assign_role(uuid,text,timestamptz,text)'::regprocedure);
  patched := replace(src, 'perform private.assert_can_delegate(actor, member,
    case when role_name = ''operations_admin'' then array_remove(wanted, ''staff.manage'') else wanted end);',
'if role_name = ''operations_admin'' and not private.is_root_owner() then
    raise exception ''Chỉ Chủ sàn gốc được gán vai trò Quản trị viên cao cấp'' using errcode = ''42501'';
  end if;
  perform private.assert_can_delegate(actor, member, wanted);');
  if patched = src then raise exception 'staff_assign_role đã khác bản dự kiến'; end if;
  execute patched;
end $$;

update private.staff_roles set description = 'Vận hành toàn sàn: kiểm duyệt, ký gửi và chi trả, quyên góp, dữ liệu, phân vai trò cho người khác (chỉ Chủ sàn gốc gán hoặc thu hồi vai trò này)'
where key = 'operations_admin';
