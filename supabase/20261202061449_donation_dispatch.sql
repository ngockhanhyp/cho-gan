begin;

alter table public.donation_requests
  alter column campaign_id drop not null,
  add column dispatch_date date,
  add column arrival_date date,
  drop constraint donation_requests_status_check,
  add constraint donation_requests_status_check check (status in
    ('submitted', 'approved', 'received', 'dispatched', 'delivered', 'declined', 'returned', 'cancelled')),
  add constraint donation_dispatch_requires_campaign check
    (dispatch_date is null or (campaign_id is not null and arrival_date is not null and arrival_date >= dispatch_date));

alter table public.donation_events
  add column dispatch_date date,
  add column arrival_date date;

grant update (campaign_id, dispatch_date, arrival_date) on public.donation_requests to authenticated;

create or replace function private.guard_donation_request() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  owner_access boolean := public.is_passy_owner();
  today date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
begin
  if actor is null then
    raise exception 'Cần đăng nhập.';
  end if;
  if tg_op = 'INSERT' then
    if new.campaign_id is not null then
      perform 1 from public.donation_campaigns
        where id = new.campaign_id and is_open for share;
      if not found then
        raise exception 'Đợt tiếp nhận đã đóng.';
      end if;
    end if;
  else
    if not (
      (actor = old.donor_id and old.status in ('submitted', 'approved')
        and new.status = 'cancelled' and new.note = '')
      or
      (owner_access is true and length(trim(new.note)) >= 5 and (
        (old.status = 'submitted' and new.status in ('approved', 'declined'))
        or (old.status = 'approved' and new.status in ('received', 'declined'))
        or (old.status = 'received' and new.status in ('dispatched', 'returned'))
        or (old.status = 'dispatched' and new.status in ('dispatched', 'delivered', 'returned'))
      ))
    ) then
      raise exception 'Trạng thái đã thay đổi hoặc thao tác không được phép.';
    end if;

    if new.status = 'dispatched' then
      if old.status = 'received' then
        if new.campaign_id is null or new.dispatch_date is null or new.dispatch_date > today then
          raise exception 'Chọn đợt và ngày thực gửi hợp lệ.';
        end if;
        perform 1 from public.donation_campaigns
          where id = new.campaign_id and is_open for share;
        if not found then
          raise exception 'Đợt tiếp nhận đã đóng.';
        end if;
      elsif (new.campaign_id, new.dispatch_date) is distinct from (old.campaign_id, old.dispatch_date)
         or (new.arrival_date, new.note) is not distinct from (old.arrival_date, old.note) then
        raise exception 'Chỉ cập nhật thông tin lộ trình hoặc ngày dự kiến đến.';
      end if;

      if new.arrival_date is null or new.arrival_date < new.dispatch_date then
        raise exception 'Ngày đến dự kiến phải từ ngày gửi trở đi.';
      end if;
    elsif new.status = 'delivered' then
      if (new.campaign_id, new.dispatch_date) is distinct from (old.campaign_id, old.dispatch_date)
         or new.arrival_date is null or new.arrival_date < old.dispatch_date or new.arrival_date > today then
        raise exception 'Ngày bàn giao thực tế không hợp lệ.';
      end if;
    elsif (new.campaign_id, new.dispatch_date, new.arrival_date)
        is distinct from (old.campaign_id, old.dispatch_date, old.arrival_date) then
      raise exception 'Chỉ cập nhật lộ trình bằng thao tác gửi đi hoặc bàn giao.';
    end if;
  end if;

  insert into public.donation_events(request_id, status, note, dispatch_date, arrival_date)
  values (new.id, new.status, new.note,
    case when new.status = 'dispatched' then new.dispatch_date end,
    case when new.status in ('dispatched', 'delivered') then new.arrival_date end);
  return new;
end;
$$;

commit;
