# Cùng phát triển Passy

Mỗi người tạo nhánh từ origin/staging. Ví dụ, chạy các lệnh sau trong thư mục làm việc sạch.

    git fetch origin
    git switch -c feature/auction origin/staging
    flutter pub get
    flutter run -d chrome --dart-define=PASSY_STAGING=true

Mở PR vào staging. Mô tả chức năng, thay đổi SQL, Edge Functions, biến môi trường và cách hoàn tác. Phối hợp trước khi sửa cùng bảng. Không đưa khóa, dữ liệu thật hoặc ảnh chụp tài khoản vào kho công khai.

## Kiểm tra bản thử

Chạy flutter test và flutter test --dart-define=PASSY_STAGING=true. Sau khi tích hợp, kiểm tra Build Passy staging và tải artifact passy-staging-web nếu cần. Bản build độc lập dùng passy-staging. Kiểm tra project trước mọi thao tác ghi. Không cấp quyền tổ chức Supabase có chứa production cho cộng tác viên staging.

- Trang thử trên https://passy-staging.pages.dev/ và https://test.passy.id.vn/ sau khi TLS sẵn sàng.
- Nếu xuất bản thủ công, chỉ tải nội dung artifact đã kiểm tra lên Cloudflare Pages project passy-staging, nhánh staging. Xác minh giao diện và commit trước khi thông báo.
- Để tự động hóa, chủ dự án đặt CF_PAGES_TOKEN trong môi trường staging-publish giới hạn main, CF_ACCOUNT_ID trong biến môi trường đó, sau đó bật biến kho PASSY_AUTO_PUBLISH=true. Workflow trên main chỉ xử lý tệp tĩnh từ artifact. Tắt biến này để trở lại xuất bản thủ công.
- Môi trường staging dùng STAGING_GOONG_TILES_KEY, STAGING_GOONG_PLACES_KEY và các biến STAGING_FIREBASE_* riêng. Khi thiếu khóa, kiểm tra lại tính năng bản đồ và thông báo. Không lấy khóa thật làm dự phòng.
- Không mời người có quyền ghi khi còn bí mật production ở cấp kho. Chỉ chia sẻ Supabase sau khi kiểm tra cả tổ chức, quyền và các tích hợp bên ngoài.

## Phát hành

Chủ dự án duyệt từng thay đổi trước khi cập nhật main. Kiểm tra tương thích dữ liệu và sao lưu trước khi áp dụng SQL đã được phê duyệt. Không đồng bộ bảng dữ liệu người dùng giữa các môi trường. Trang chính chỉ build từ main. Goong production dùng production-web và android-release. Goong staging giới hạn theo hai tên miền thử nghiệm. Khóa ký Android nằm trong android-release, chỉ main được dùng. Khi lỗi, xuất bản lại bản ổn định đã biết của đúng môi trường, không force push.
