# send-push (Web Push)
Đã áp dụng lên production ngày 12/12/2026 (chủ dự án duyệt).

- Khóa VAPID: khóa công khai nằm trong mã (và `PASSY_VAPID_PUBLIC_KEY` mặc định ở lib/inbox_updates.dart); khóa riêng và bí mật webhook nằm trong Vault (`vapid_private_key`, `push_webhook_secret`), đọc qua `public.push_config()`.
- Deploy `send-push` với `verify_jwt = false` (xác thực bằng header `x-push-secret`).
- Migration: `20261212100000_push_notifications.sql`.
- Đổi khóa: tạo bằng `npx web-push generate-vapid-keys`, cập nhật Vault, khóa công khai trong mã, mọi người sẽ phải đăng ký lại.
