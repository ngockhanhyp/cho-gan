-- Cho Quản trị viên cao cấp quyền nhập tin hàng loạt (data.import).
-- Hàm owner_import_listings đã kiểm quyền ở máy chủ, giới hạn 50 tin/lô, chỉ nhận ảnh trong thư mục của chính người nhập,
-- tin luôn đứng tên người nhập và có ghi nhật ký; tin nhập nhầm vẫn ẩn/xóa được theo quyền riêng.
insert into private.staff_role_permissions(role_key, permission)
values ('operations_admin', 'data.import') on conflict do nothing;

do $$
declare src text; patched text;
begin
  src := pg_get_functiondef('public.owner_import_listings(uuid,jsonb)'::regprocedure);
  patched := replace(src, 'Chỉ chủ Passy được đăng hàng loạt', 'Tài khoản chưa được cấp quyền nhập dữ liệu');
  if patched = src then raise exception 'owner_import_listings đã khác bản dự kiến'; end if;
  execute patched;
end $$;
