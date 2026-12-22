# zalo-auth (Đăng nhập bằng Zalo)

Supabase Auth không có sẵn Zalo, nên hàm này tự làm phần máy chủ. Mã nguồn app: `lib/zalo_auth.dart`,
trang nhận kết quả: `web/zalo-callback.html`, migration: `supabase/20261221140000_zalo_login.sql`.

## Luồng

1. App (web hoặc Android) gọi `GET /functions/v1/zalo-auth`. Nếu đã có secret, hàm trả `{ enabled: true, app_id }`
   và nút "Tiếp tục với Zalo" hiện ra; nếu chưa có thì nút ẩn.
2. Bấm nút: app tạo `state` (bắt đầu bằng `w` cho web, `a` cho Android) và `code_verifier`, lưu trong máy,
   rồi mở `https://oauth.zaloapp.com/v4/permission?app_id=…&redirect_uri=…&code_challenge=…&state=…` (PKCE S256).
3. Zalo trả về `zalo-callback.html?code=…&state=…`.
   - Web: trang cất kết quả vào `localStorage` (`passy.zalo.return`) rồi mở lại app ở cùng địa chỉ.
   - Android: trang mở lại app qua `vn.passy.app://login-callback/?zalo=1&code=…&state=…` (có nút dự phòng).
4. App kiểm `state` khớp với lần bấm trong 15 phút, rồi `POST` `{ code, code_verifier }` tới hàm.
5. Hàm đổi mã tại `https://oauth.zaloapp.com/v4/access_token` (header `secret_key`), lấy hồ sơ
   `https://graph.zalo.me/v2.0/me?fields=id,name,picture`, tìm tài khoản theo mã Zalo trong
   `private.zalo_identities` hoặc tạo tài khoản mới (tên Zalo, ảnh đại diện chép vào kho ảnh Passy),
   rồi trả `token_hash` dùng một lần. App gọi `auth.verifyOTP(type: magiclink, tokenHash)` để có phiên.

Zalo không trả email. Tài khoản Zalo dùng địa chỉ nội bộ `zalo-<mã>@zalo.passy.id.vn`, không nhận thư và Passy
không gửi thư tới đó. Người đã có tài khoản Google/email mà đăng nhập Zalo sẽ có tài khoản riêng (chưa có mục liên kết).

Giới hạn: mỗi IP 20 lần thử trong 10 phút (`public.zalo_login_throttle`, chỉ service_role gọi được).

## Cài đặt (chủ dự án làm)

1. **Zalo for Developers** (developers.zalo.me) → ứng dụng Passy → *Đăng nhập* (Login) → nền tảng Web:
   - Home URL: `https://passy.id.vn/`
   - Callback URL (thêm cả hai):
     - Bản thử: `https://passy.id.vn/test/zalo-callback.html`
     - Bản chính: `https://passy.id.vn/zalo-callback.html`
   - Quyền cần: tên và ảnh đại diện (mặc định của đăng nhập Zalo).
   - Khi ứng dụng chưa được Zalo duyệt "kích hoạt", chỉ tài khoản quản trị/người thử của ứng dụng đăng nhập được.
2. **Supabase** → project `passy-staging` → *Edge Functions* → *Secrets* → thêm:
   - `ZALO_APP_ID` = ID ứng dụng (dãy số)
   - `ZALO_APP_SECRET` = Khóa bí mật của ứng dụng
   Không cần triển khai lại; trong khoảng một phút nút Zalo sẽ hiện trên `passy.id.vn/test/`.
3. Nếu Zalo yêu cầu xác thực tên miền `passy.id.vn`: gửi mã xác thực (thẻ meta hoặc tên tệp HTML Zalo đưa)
   để thêm vào `web/` và triển khai.

## Triển khai

- Hàm deploy với `verify_jwt = false` (người gọi chưa đăng nhập; PKCE + state + giới hạn IP bảo vệ).
- Bản thử: đã deploy lên `passy-staging` (efhxwiqbbmtctwjzunpw) ngày 21/12/2026.
- Bản chính: cần chủ dự án đồng ý; chạy migration `20261221140000_zalo_login.sql`, deploy hàm, thêm hai secret
  trên project production, rồi gộp code vào `main`.

## Zalo chặn máy chủ ngoài Việt Nam (22/12/2026)

Thử thật trên bản thử: đổi mã lấy token chạy được, nhưng `graph.zalo.me/v2.0/me` trả lỗi -501
"Personal information is limited due to IP address not inside Vietnam", kể cả khi chỉ xin `id`.
Đã thử và đều bị chặn: Supabase Edge Function (Seoul), Cloudflare Worker (đi ra từ Hong Kong),
Vercel Function (iad1, Mỹ). Muốn đăng nhập Zalo chạy được cần một máy chủ có IP Việt Nam
chuyển tiếp cuộc gọi lấy hồ sơ (`graphMe`), hoặc dùng cách đăng nhập khác.
