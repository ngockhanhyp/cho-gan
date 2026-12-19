# Kế hoạch dọn số điện thoại và địa chỉ khỏi hồ sơ đăng nhập

Cập nhật 19/12/2026. Chưa thực hiện; cần chủ Passy duyệt trước khi đổi dữ liệu thật.

## Hiện trạng

- Passy lưu số điện thoại liên hệ (`passy_contact_phone`) và sổ địa chỉ kèm tọa độ
  (`passy_places`, `passy_default_place`, bản cũ `passy_place_home`) trong
  `auth.users.raw_user_meta_data`.
- Production ngày 19/12: 17 tài khoản có số điện thoại, 15 tài khoản có sổ địa chỉ,
  3 tài khoản còn khóa cũ `passy_place_home`.
- Dữ liệu này nằm trong mã đăng nhập (JWT) nên đi kèm mọi request và được lưu trong
  bộ nhớ trình duyệt. Người khác không đọc được, nhưng nó rộng hơn mức cần.

## Ai đang đọc

- App: `lib/account_places.dart` (sổ địa chỉ, địa chỉ mặc định, ảnh đại diện) và form
  hồ sơ trong `lib/cloud_app.dart` (đọc và ghi số điện thoại, sổ địa chỉ).
- Database: `on_signup`, `staff_member_profile`, `staff_member_avatars`,
  `staff_conversation_overview`, `delete_my_account`, `staff_delete_account`.

## Khi xóa tài khoản

- Cả hai hàm xóa đã xử lý: xóa hẳn `auth.users`, hoặc nếu còn dữ liệu liên kết thì
  đặt `raw_user_meta_data = '{}'`, xóa phiên đăng nhập và ẩn tin.
- Còn thiếu: ở nhánh ẩn danh, tọa độ trong `private.stage_map_places`,
  `private.recovered_map_pins` và `private.restored_registered_locations` vẫn giữ lại
  (chỉ tự xóa khi hồ sơ bị xóa hẳn). Tin đã ẩn nên không hiện công khai, nhưng nên xóa.

## Đề xuất (3 bước, làm trên passy-staging trước)

1. Tạo bảng `private.account_contacts(user_id, phone, places jsonb, default_place)`
   với RLS chặn mọi truy cập trực tiếp; thêm hàm `my_contact()` và `save_my_contact(...)`.
   Hàm nhân sự đọc từ bảng này thay vì metadata.
2. Đổi app sang dùng hai hàm trên, giữ đọc metadata làm dự phòng một thời gian; chép
   dữ liệu cũ sang bảng mới bằng một migration.
3. Sau khi app mới đã lên bản chính, xóa các khóa `passy_contact_phone`, `passy_places`,
   `passy_default_place`, `passy_place_home` khỏi metadata, và bổ sung xóa tọa độ trong
   3 bảng private ở nhánh ẩn danh của hai hàm xóa tài khoản.
