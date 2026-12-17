# Kiểm tra Passy trên Android và web

So sánh APK và trang /test/ từ cùng một commit staging. APK CI staging và web `/test/` dùng chung passy-staging. Khi build APK thử cục bộ, thêm `--dart-define=PASSY_STAGING=true` vì bản mặc định dùng production. Dùng dữ liệu giả trên backend thử riêng cho các bước gửi đơn, đăng tin và xuất dữ liệu.

| Màn hình | Cách kiểm tra |
| --- | --- |
| Bản đồ | Mở cùng khu vực và mức thu phóng. So sánh nền, ảnh ghim, số tin và danh sách sau khi kéo bản đồ. Chạm một nhóm tin, chọn một tin rồi quay lại. |
| Chọn vị trí | Chạm và kéo ghim, chọn một địa chỉ, từ chối quyền GPS rồi chọn thủ công. Thử lại khi thiếu khóa bản đồ để kiểm tra OpenStreetMap. |
| Ký gửi | Thử chọn nhiều ảnh, xóa ảnh, thay đổi hình thức giao nhận, kiểm tra phí và vào Đơn của tôi. Trên backend thử, kiểm tra chặn quay lại khi đang gửi. |
| Video | Chọn một video có khung hình đầu dễ nhận biết. Kiểm tra ảnh bìa và thử thêm ảnh riêng khi thiết bị không đọc được video. |
| Quyên góp | Mở trang giới thiệu, bấm đăng ký, kiểm tra phiên đăng nhập và liên kết sao chép. |
| Quản trị | Dùng tài khoản được cấp quyền, tải mẫu CSV, thử tệp có dấu và XLSX, kiểm tra cột, ảnh, số tin trước khi xác nhận. Thử hủy lưu CSV. |

## Các phần dùng chung

- Bản đồ chợ và chọn vị trí dùng web/passy-goong.js hoặc web/passy-map.js. Goong được ưu tiên khi có khóa. Nếu nhà cung cấp giới hạn tên miền, kiểm tra quyền sử dụng của Android WebView trước khi phát hành. Không mở rộng quyền của khóa web cho mọi tên miền.
- Android đóng gói biểu mẫu web/ky-gui-dem-mua cùng các tài nguyên khai báo trong pubspec.yaml. Khi thêm tệp mới, cập nhật danh sách tài nguyên. Việc gửi đơn do lib/consignment_intake.dart xử lý trên cả hai nền tảng.
- Trang giới thiệu và quyên góp công khai trên Android lấy nội dung từ passy.id.vn. Đăng ký quyên góp dùng phiên Flutter. Camera, thông báo, chọn tệp và trích ảnh video dùng chức năng của thiết bị.
- Google Sheets riêng tư trên Android cần tải thành XLSX rồi nhập. Không cần đổi quyền chia sẻ. Trình đọc xử lý trang tính đầu tiên, giá trị đã lưu, liên kết và ảnh từ công thức IMAGE đơn giản.
