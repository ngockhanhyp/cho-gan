-- Đăng nhập bằng Zalo (Edge Function zalo-auth).
-- Supabase Auth không có sẵn Zalo, nên hàm zalo-auth tự đổi mã Zalo lấy hồ sơ rồi
-- tạo hoặc mở tài khoản Passy tương ứng. Bảng dưới đây giữ liên kết mã Zalo (theo ứng dụng)
-- với tài khoản; chỉ service_role (hàm zalo-auth) đọc và ghi được.

create table if not exists private.zalo_identities (
  zalo_id text primary key check (zalo_id ~ '^[0-9]{1,32}$'),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  last_login_at timestamptz not null default now()
);
alter table private.zalo_identities enable row level security;
revoke all on private.zalo_identities from public, anon, authenticated;

-- Giới hạn số lần thử đăng nhập Zalo theo địa chỉ IP (lưu dạng băm, xóa sau một ngày).
create table if not exists private.zalo_login_attempts (
  id bigint generated always as identity primary key,
  ip_hash text not null,
  created_at timestamptz not null default now()
);
create index if not exists zalo_login_attempts_ip on private.zalo_login_attempts (ip_hash, created_at desc);
alter table private.zalo_login_attempts enable row level security;
revoke all on private.zalo_login_attempts from public, anon, authenticated;

-- true nếu còn được thử: tối đa 20 lần trong 10 phút cho mỗi IP.
create or replace function public.zalo_login_throttle(p_ip_hash text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare recent int;
begin
  if p_ip_hash is null or length(p_ip_hash) < 16 then return false; end if;
  delete from private.zalo_login_attempts where created_at < now() - interval '1 day';
  select count(*) into recent from private.zalo_login_attempts
   where ip_hash = p_ip_hash and created_at > now() - interval '10 minutes';
  if recent >= 20 then return false; end if;
  insert into private.zalo_login_attempts(ip_hash) values (p_ip_hash);
  return true;
end;
$$;

-- Tài khoản đã liên kết với mã Zalo này (nếu tài khoản còn tồn tại).
create or replace function public.zalo_identity_user(p_zalo_id text)
returns uuid language sql stable security definer set search_path = '' as $$
  select z.user_id from private.zalo_identities z
  join auth.users u on u.id = z.user_id
  where z.zalo_id = p_zalo_id;
$$;

-- Ghi liên kết sau khi tạo tài khoản; trả về tài khoản thực sự được liên kết
-- (nếu hai lần đăng nhập chạy cùng lúc, lần đến sau nhận tài khoản của lần đầu).
create or replace function public.zalo_identity_link(p_zalo_id text, p_user uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare linked uuid;
begin
  insert into private.zalo_identities(zalo_id, user_id) values (p_zalo_id, p_user)
  on conflict (zalo_id) do update set last_login_at = now()
  returning user_id into linked;
  return linked;
end;
$$;

revoke all on function public.zalo_login_throttle(text) from public, anon, authenticated;
revoke all on function public.zalo_identity_user(text) from public, anon, authenticated;
revoke all on function public.zalo_identity_link(text, uuid) from public, anon, authenticated;
grant execute on function public.zalo_login_throttle(text) to service_role;
grant execute on function public.zalo_identity_user(text) to service_role;
grant execute on function public.zalo_identity_link(text, uuid) to service_role;
