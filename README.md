# Passy

Passy là sàn mua bán đồ cũ theo khu vực, cho phép giao dịch trực tiếp miễn phí. Web và Android dùng chung mã nguồn Flutter.

- Trang chính: https://passy.id.vn/
- Bản thử (staging): https://passy.id.vn/test/

## Quy tắc làm việc (quan trọng)

Xem thêm `AGENTS.md`.

1. Mọi thay đổi làm trên nhánh `staging` trước. Nhánh này được phục vụ tại `/test/`.
2. Chỉ đưa lên `main` (trang chính) khi chủ dự án nói rõ "áp dụng lên main".
3. Web `/test/`, APK và AAB từ CI ngoài main dùng Supabase riêng. Chạy thử cục bộ bằng `flutter run --dart-define=PASSY_STAGING=true`. Trang chính và ứng dụng Android mặc định vẫn dùng production.
4. Thay đổi cơ sở dữ liệu (migration SQL, Edge Function, mã bí mật) không tự lên production khi merge mã. Cần chủ dự án duyệt và áp dụng riêng. Thử thay đổi không tương thích trên một backend riêng dùng một lần.

## Tính năng hiện có

**Mua bán**
- Tài khoản email/mật khẩu, đăng nhập Google và Facebook, quên và đặt lại mật khẩu.
- Đăng tin nhiều ảnh (tối đa 5 MB mỗi ảnh), có video, chụp ảnh bằng camera Passy trên web; sửa tin; trạng thái đang bán, đang hẹn, đã bán, ẩn.
- Tìm kiếm, lọc theo danh mục, khu vực hành chính Việt Nam, gợi ý tìm kiếm trên màn hình rộng.
- Bản đồ chợ: xem tin theo vùng bản đồ đang hiển thị, tin gần bạn, dạng lưới hoặc danh sách.
- Yêu thích đồng bộ theo tài khoản.
- Chat riêng theo từng món (có ảnh, trả lời, biểu cảm), lịch hẹn gặp (đề xuất, chấp nhận, hủy, hai bên xác nhận hoàn tất).
- Đánh giá chỉ sau giao dịch đã được hai bên xác nhận.
- Chặn liên hệ, báo cáo tin; tin đã xóa chuyển sang chế độ chỉ đọc.
- Thông báo trên web khi đang mở ứng dụng.

**Cộng đồng và dịch vụ**
- Cộng đồng chung cư vào bằng mã mời, bảng tin và trả lời bài. Mã mời không đồng nghĩa với xác minh cư trú.
- Ký gửi: gửi đồ cho Passy bán hộ, có kho, lô hàng, quy trình xử lý và hoa hồng tối đa 450.000 đ mỗi món.
- Quyên góp đồ cũ (trang `quyen-gop`).
- Trang giới thiệu Passy, phòng trưng bày, điều khoản, quyền riêng tư.
- Ba ngôn ngữ: Việt, Anh, Hàn (xem `docs/languages.md`).

**Quản trị**
- Chủ sàn: bảng điều khiển, xem và xuất dữ liệu (CSV, Google Sheets), nhập tin hàng loạt, ủy quyền nhân viên (báo cáo, ký gửi, huy hiệu Passy).
- Quản trị được xác định bằng bảng `admin_emails` riêng có RLS và email đã được Supabase xác nhận, không dùng `user_metadata`.

## Công nghệ

| Thành phần | Dùng |
| --- | --- |
| Ứng dụng | Flutter (Dart ^3.13.5), web và Android |
| Backend | Supabase: Postgres + RLS, Auth, Storage, Edge Functions (Singapore, gói Free) |
| Bản đồ và địa điểm | flutter_map, Goong, Google Maps/Places |
| Web tĩnh | HTML/CSS/JS trong `web/` (trang giới thiệu, ký gửi, quyên góp, quản trị, SEO) |
| Hosting | GitHub Pages, tự động build và deploy bằng GitHub Actions |

## Cấu trúc thư mục

- `lib/`: mã Dart của ứng dụng. `main.dart` là điểm vào trực tuyến, `cloud_app.dart` là phần lõi, `demo_main.dart` là bản mẫu cục bộ tách riêng (không dùng dữ liệu thật).
- `web/`: trang tĩnh, JavaScript phụ trợ, hình ảnh các trang giới thiệu.
- `supabase/`: migration SQL (đánh số `001` đến `026`, sau đó theo thời gian) và Edge Function `owner-sheet-export`.
- `test/`: kiểm thử Flutter. `tool/`: công cụ phụ (sinh bản dịch, tạo trang SEO, server cục bộ, kiểm tra đăng nhập mạng xã hội).
- `locales/`: bản dịch Anh và Hàn. `docs/`: tài liệu ngôn ngữ, đăng nhập mạng xã hội, hiệu ứng trang giới thiệu.
- `android/`, `assets/`: phần Android và tài nguyên.

## Chạy và build

Cần Flutter stable có Dart từ 3.13.5 trở lên.

```bash
flutter pub get
flutter analyze
flutter test
flutter build web --dart-define=PASSY_STAGING=true --release --no-web-resources-cdn --no-wasm-dry-run
node tool/serve.cjs                       # phục vụ bản build web ở http://127.0.0.1:8788
flutter build apk --dart-define=PASSY_STAGING=true --release --target-platform android-arm64
```

Một số khóa bản đồ truyền qua `--dart-define`: `PASSY_GOOGLE_MAPS_KEY`, `PASSY_PLACES_KEY`, `PASSY_GOONG_TILES_KEY`, `PASSY_GOONG_PLACES_KEY`. Quy trình deploy lấy các giá trị này từ biến và secret của GitHub. Khi chạy cục bộ không có khóa, phần bản đồ và tìm địa điểm có thể bị giới hạn.

## Deploy

`.github/workflows/deploy-web.yml` chạy khi có thay đổi trong `lib/`, `web/`, `assets/`, `tool/seo/` hoặc `pubspec`, và chạy hằng ngày lúc 03:00 giờ Việt Nam để cập nhật trang SEO từ tin công khai.
- Build chạy từ `main`. Mỗi lần build tạo trang chính và nhúng thêm bản staging vào `/test/`.
- Đẩy lên `staging` sẽ kích hoạt build từ `main`, vì vậy bản `/test/` chỉ cập nhật sau khi workflow trên `main` chạy.
- Hiện quy trình **chưa chạy `flutter analyze` và `flutter test`** trước khi deploy.
- Tên miền: `web/CNAME` chứa `passy.id.vn`, `base href` là `/`.

## Supabase

- Web `/test/` và trang SEO thử dùng `passy-staging` (`efhxwiqbbmtctwjzunpw`). Dùng tài khoản thử riêng. Khi dựng mới, áp dụng SQL theo thứ tự, thêm `supabase/staging/map.sql` ngay trước `20261217040000_location_sync.sql`. Bỏ bốn tệp khôi phục vị trí từ `20261217041000` đến `20261217044000`. Trong bản SQL push cho staging, thay URL hàm bằng URL dự án thử. Không dùng bí mật production.
- Production `yfqvfkmbvaaujheiivuz`. Khóa publishable được phép nằm trong ứng dụng (`lib/supabase_config.dart`). **Không** đưa service-role key hay mật khẩu cơ sở dữ liệu vào mã nguồn.
- Migration được áp dụng thủ công qua SQL Editor. Không chạy lại migration đã áp dụng.
- Tính năng xuất Google Sheets cần: chạy `supabase/20261206010000_owner_export_media.sql`, đưa Edge Function `owner-sheet-export` lên, và cài 3 secret `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `GOOGLE_REFRESH_TOKEN` (phạm vi `drive.file`). Nếu chưa cấu hình, nút xuất sẽ báo chưa kết nối Google Drive.
- Ảnh camera Passy trong tin đăng cần migration `20261206000000_allow_passy_capture_gallery_paths.sql`.
- Đăng nhập mạng xã hội: xem `docs/social-login-setup.md`. Supabase Auth cần Site URL `https://passy.id.vn/` và Redirect URLs có `https://passy.id.vn/**`.

## Kiểm chứng gần nhất (12/12/2026)

- `flutter test`: 38 bài, tất cả đạt.
- `flutter analyze`: 0 lỗi, còn các cảnh báo gợi ý (một số mã thừa và cảnh báo `setState` trong file `part`).
- `flutter build web` thành công.
- Chưa kiểm tra đầy đủ end-to-end (đăng nhập, chat, ký gửi) trên hai thiết bị thật.

## Giới hạn đã biết

- Chưa có thanh toán online. Giao dịch là gặp trực tiếp.
- Chưa có thông báo đẩy khi đóng ứng dụng.
- Danh sách chưa phân trang: trang chủ 200 tin mới nhất, cộng đồng 100 bài, chat 100 tin gần nhất, trả lời bài 200.
- Chưa xác thực cư trú hay doanh nghiệp. Chưa có xóa tài khoản tự phục vụ, giới hạn tần suất nghiệp vụ và chống spam nâng cao.
- Email xác nhận dùng cấu hình Supabase mặc định. Cần SMTP riêng trước khi mở đăng ký đại trà.
- APK ký khóa thử, chỉ dùng thử nội bộ. Chưa phát hành Google Play, chưa có bản iOS.
- Ít kiểm thử tự động so với kích thước mã (khoảng 21.000 dòng Dart), chưa có giám sát vận hành.

## Tham chiếu sản phẩm

Passy bám theo cốt lõi của chợ địa phương kiểu 당근 (Daangn): giao dịch trực tiếp miễn phí, tin dạng ảnh và giá, chat gắn với món hàng, lịch hẹn và phản hồi. Tên, biểu tượng và mã nguồn là của riêng Passy. Passy chưa đạt tương đương toàn bộ tính năng và quy mô của 당근.
