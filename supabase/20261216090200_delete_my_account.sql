-- Người dùng tự xóa tài khoản ngay trong app (Google Play bắt buộc với app có tài khoản).
-- Cùng cách làm với staff_delete_account: xóa hẳn nếu được, còn nếu tài khoản đã có
-- giao dịch hoặc tin nhắn mà người khác cần giữ thì ẩn danh hóa và khóa vĩnh viễn.
create or replace function public.delete_my_account()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  u record;
  mode text;
begin
  if me is null then raise exception 'Bạn cần đăng nhập' using errcode = '42501'; end if;
  if exists (select 1 from auth.users x join public.admin_emails a on lower(a.email) = lower(x.email) where x.id = me) then
    raise exception 'Tài khoản Chủ sàn gốc không tự xóa được' using errcode = '42501';
  end if;
  if cardinality(private.active_access(me)) > 0 then
    raise exception 'Tài khoản đang giữ vai trò nhân sự. Hãy nhờ quản trị viên thu hồi vai trò trước khi xóa.' using errcode = '42501';
  end if;
  select au.id, au.email, p.name into u from auth.users au left join public.profiles p on p.id = au.id where au.id = me;
  if not found then raise exception 'Không tìm thấy tài khoản'; end if;

  delete from public.push_subscriptions where user_id = me;
  begin
    delete from auth.users where id = me;
    mode := 'deleted';
  exception when foreign_key_violation then
    mode := 'anonymized';
    update public.listings set status = 'hidden', moderated = true where owner_id = me;
    update public.profiles set name = 'Tài khoản đã xóa', area = '' where id = me;
    update auth.users set email = 'deleted+' || me::text || '@invalid.local', phone = null,
      raw_user_meta_data = '{}'::jsonb, banned_until = 'infinity' where id = me;
    delete from auth.identities where user_id = me;
    delete from auth.refresh_tokens where user_id::text = me::text;
    delete from auth.sessions where user_id = me;
  end;

  insert into private.account_deletions(user_id, email, name, mode, reason, deleted_by)
    values (me, u.email, u.name, mode, 'Người dùng tự xóa tài khoản', me);
  return jsonb_build_object('mode', mode);
end $$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
