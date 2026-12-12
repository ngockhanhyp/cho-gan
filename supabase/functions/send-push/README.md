# send-push (Web Push)
Cần chủ dự án duyệt trước khi áp dụng lên production (migration, Edge Function, secret).

1. Tạo khóa VAPID: `npx web-push generate-vapid-keys`.
2. Secret Edge Function: `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY`, `VAPID_SUBJECT` (mailto:...), `PUSH_WEBHOOK_SECRET`.
3. Vault: `select vault.create_secret('<cùng PUSH_WEBHOOK_SECRET>', 'push_webhook_secret');`
4. Deploy `send-push` với `verify_jwt = false`.
5. Áp dụng `20261212100000_push_notifications.sql`.
6. Build web với `--dart-define PASSY_VAPID_PUBLIC_KEY=<khóa công khai>` (đặt thành secret/biến trong GitHub Actions).
