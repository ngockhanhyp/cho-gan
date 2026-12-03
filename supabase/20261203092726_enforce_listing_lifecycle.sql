begin;

create function private.guard_market_listing_lifecycle()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  -- Marketplace transaction and administrator functions write with their own
  -- database role. Direct writes by clients must use the seller rules.
  if current_user in ('authenticated', 'anon') then
    if tg_op = 'INSERT' then
      if new.status is distinct from 'available' then
        raise exception 'Tin mới phải ở trạng thái đang bán' using errcode = '42501';
      end if;
    elsif old.status = 'hidden' or old.moderated then
      raise exception 'Tin đã xóa chỉ có thể xem' using errcode = '42501';
    elsif new.status is distinct from old.status and new.status <> 'hidden' then
      raise exception 'Trạng thái giao dịch do hệ thống cập nhật' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;

revoke all on function private.guard_market_listing_lifecycle() from public, anon, authenticated;
create trigger guard_market_listing_lifecycle
  before insert or update on public.listings
  for each row execute function private.guard_market_listing_lifecycle();

create function public.staff_remove_market_listing(target uuid, reason text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := auth.uid();
begin
  if actor is null or not (public.is_moderator() or public.is_passy_owner()) then
    raise exception 'Chỉ quản trị viên được xóa tin của thành viên' using errcode = '42501';
  end if;
  if length(trim(coalesce(reason, ''))) not between 5 and 300 then
    raise exception 'Lý do phải từ 5 đến 300 ký tự' using errcode = '22023';
  end if;

  update public.listings set status = 'hidden', moderated = true
  where id = target and (status <> 'hidden' or not moderated);
  if not found then return false; end if;

  insert into public.moderation_log(actor_id, action)
  values (actor, concat('Xóa tin ', target, ' · ', trim(reason)));
  return true;
end;
$$;

revoke all on function public.staff_remove_market_listing(uuid,text) from public, anon;
grant execute on function public.staff_remove_market_listing(uuid,text) to authenticated;

commit;
