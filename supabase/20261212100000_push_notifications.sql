-- Web Push cho tin nhắn và lịch hẹn: nhận thông báo cả khi đã đóng trang Passy.
-- Đã áp dụng lên production ngày 12/12/2026. Xem supabase/functions/send-push/README.md.

create extension if not exists pg_net;

create table public.push_subscriptions (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  endpoint text not null unique check (length(endpoint) between 20 and 2000),
  p256dh text not null,
  auth text not null,
  user_agent text,
  created_at timestamptz not null default now()
);
create index push_subscriptions_user on public.push_subscriptions(user_id);
alter table public.push_subscriptions enable row level security;
revoke all on public.push_subscriptions from public, anon, authenticated;
grant select, insert, update, delete on public.push_subscriptions to authenticated;
create policy push_subscriptions_own on public.push_subscriptions
  for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Một trình duyệt chỉ thuộc một tài khoản tại một thời điểm: đăng nhập tài khoản khác sẽ chuyển quyền nhận.
create function public.register_push_subscription(sub_endpoint text, sub_p256dh text, sub_auth text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Cần đăng nhập'; end if;
  insert into public.push_subscriptions(user_id, endpoint, p256dh, auth)
  values (auth.uid(), sub_endpoint, sub_p256dh, sub_auth)
  on conflict (endpoint) do update
    set user_id = auth.uid(), p256dh = excluded.p256dh, auth = excluded.auth, created_at = now();
end;
$$;
revoke all on function public.register_push_subscription(text, text, text) from public, anon;
grant execute on function public.register_push_subscription(text, text, text) to authenticated;

-- Edge Function đọc khóa từ Vault qua hàm này (chỉ service_role gọi được).
create function public.push_config()
returns jsonb language sql security definer set search_path = '' stable as $$
  select jsonb_build_object(
    'webhook', (select decrypted_secret from vault.decrypted_secrets where name = 'push_webhook_secret' limit 1),
    'vapid_private', (select decrypted_secret from vault.decrypted_secrets where name = 'vapid_private_key' limit 1)
  );
$$;
revoke all on function public.push_config() from public, anon, authenticated;
grant execute on function public.push_config() to service_role;

-- Gọi Edge Function send-push sau khi có tin nhắn hoặc lịch hẹn mới/đổi trạng thái.
-- Bí mật dùng chung lưu trong Vault với tên push_webhook_secret (không nằm trong mã nguồn).
create function private.notify_push()
returns trigger language plpgsql security definer set search_path = '' as $$
declare secret text;
begin
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'push_webhook_secret' limit 1;
  if secret is null then return new; end if;
  perform net.http_post(
    url := 'https://yfqvfkmbvaaujheiivuz.supabase.co/functions/v1/send-push',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', secret),
    body := jsonb_build_object('kind', tg_argv[0], 'id', new.id, 'op', tg_op),
    timeout_milliseconds := 3000
  );
  return new;
exception when others then
  return new; -- không bao giờ làm hỏng việc gửi tin vì thông báo lỗi
end;
$$;

create trigger push_on_message after insert on public.messages
  for each row execute function private.notify_push('message');
create trigger push_on_appointment after insert or update of status on public.appointments
  for each row execute function private.notify_push('appointment');


-- Đăng xuất: ngừng nhận thông báo của tài khoản trên trình duyệt này.
create function public.unregister_push_subscription(sub_endpoint text)
returns void language sql security definer set search_path = '' as $$
  delete from public.push_subscriptions where endpoint = sub_endpoint and user_id = auth.uid();
$$;
revoke all on function public.unregister_push_subscription(text) from public, anon;
grant execute on function public.unregister_push_subscription(text) to authenticated;
