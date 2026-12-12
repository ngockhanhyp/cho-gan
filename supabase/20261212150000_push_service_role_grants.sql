-- send-push chạy bằng service_role nhưng dự án thu hồi quyền mặc định, nên cần cấp rõ quyền đọc.
-- Thiếu các quyền này thì hàm không tìm thấy tin nhắn/người nhận và không gửi được thông báo.
-- Đã áp dụng lên production ngày 12/12/2026.
grant select on public.messages, public.conversations, public.appointments, public.listings, public.profiles to service_role;
grant select, delete on public.push_subscriptions to service_role;
