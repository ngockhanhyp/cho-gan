-- Cho vai trò "Quản trị viên cao cấp" quyền phân quyền nhân sự.
-- Giới hạn vẫn do máy chủ giữ: chỉ gán được vai trò và quyền mà chính mình đang có,
-- không cấp được quyền phân quyền, không đụng được tài khoản chủ sàn, không tự đổi quyền mình.
insert into private.staff_role_permissions(role_key, permission) values ('operations_admin', 'staff.manage')
on conflict do nothing;
update private.staff_roles set description =
  'Toàn quyền vận hành, được gán vai trò trong phạm vi quyền của mình. Không nhập dữ liệu, chi trả ký gửi, khóa và xóa'
  where key = 'operations_admin';
