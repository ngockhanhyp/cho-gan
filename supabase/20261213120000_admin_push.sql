-- Thông báo đẩy cho nhân viên quản trị: báo cáo mới và đơn ký gửi mới.
-- Dùng lại private.notify_push() và Edge Function send-push của thông báo tin nhắn.

-- Danh sách người nhận: tài khoản gốc (admin_emails đã xác thực) và người đang giữ quyền, trừ tài khoản bị khóa.
create or replace function public.push_staff_targets(perm text)
returns setof uuid language sql stable security definer set search_path = '' as $$
  select u.id from auth.users u join public.admin_emails a on lower(a.email) = lower(u.email)
    where u.email_confirmed_at is not null
  union
  select p.id from public.profiles p where perm = any(private.member_permissions(p.id))
    and not exists (select 1 from private.account_suspensions s where s.user_id = p.id and s.lifted_at is null);
$$;
revoke all on function public.push_staff_targets(text) from public, anon, authenticated;
grant execute on function public.push_staff_targets(text) to service_role;

grant select on public.reports, public.consignment_requests to service_role;

create trigger push_on_report after insert on public.reports
  for each row execute function private.notify_push('report');
create trigger push_on_consignment after insert on public.consignment_requests
  for each row execute function private.notify_push('consignment');
