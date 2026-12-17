# Passy deployments

Implement and deploy requested product changes on the `staging` branch first. It serves the web preview at `https://passy.id.vn/test/`. Update `main` for a product change only when the owner explicitly asks to apply it to the official site.

Web /test/ and builds with PASSY_STAGING=true (including non-main Android CI) use passy-staging (efhxwiqbbmtctwjzunpw). The root site and default native builds use production (yfqvfkmbvaaujheiivuz). Verify the project before testing writes. Keep database migrations and other shared backend changes out of production until the owner approves their release. Use a separate disposable backend when testing incompatible schema or data changes.

## Kiểm thử Passy

Chọn mức theo rủi ro và ghi rõ những gì đã kiểm tra khi bàn giao.

- Nhẹ (chữ, màu, khoảng cách). Chạy kiểm thử liên quan và xem giao diện đã đổi trên màn hình nhỏ. Có thể thêm `[qa-light]` vào thông điệp commit staging để bỏ qua máy ảo khi chỉ sửa trình bày.
- Tiêu chuẩn (tính năng, sửa lỗi). Kiểm tra code, chạy Flutter analyze và test, build web và APK. Xem kết quả Android trong Build Passy Android, đối chiếu ảnh với web thử và bản trước, thao tác thêm trên luồng đã đổi. Sửa và chạy lại nếu phát hiện lỗi do thay đổi.
- Toàn diện (trước phát hành). Thêm nhiều kích thước màn hình và phiên bản Android, kiểm tra thiết bị thật, hiệu năng, quyền truy cập và các hành trình chính. Dùng backend thử riêng cho kiểm thử ghi dữ liệu. Xem docs/platform-parity.md. Báo rõ phần chưa kiểm chứng.

Máy ảo tự động chỉ chạy với khách. Ảnh trên kho công khai chỉ lưu một ngày. Không thu thập màn hình tài khoản, tin nhắn hay dữ liệu đăng nhập. Kiểm tra cảnh báo bản đồ dự phòng ngay cả khi job xanh. Việc đánh giá ảnh và so sánh web vẫn cần thực hiện riêng.
