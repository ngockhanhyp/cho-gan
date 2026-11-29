create or replace function public.propose_meeting(thread uuid, location text, meeting_time timestamptz)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  deal public.conversations;
  item public.listings;
  result uuid;
begin
  select * into deal from public.conversations where id = thread;
  if not found or auth.uid() is null or auth.uid() not in (deal.buyer_id, deal.seller_id)
     or not public.can_contact(deal.buyer_id, deal.seller_id) then
    raise exception 'Không có quyền hẹn gặp';
  end if;
  select * into item from public.listings where id = deal.listing_id for update;
  if item.moderated or item.status in ('hidden', 'sold') then
    raise exception 'Tin này đã đóng giao dịch';
  end if;
  if meeting_time is null or meeting_time <= now() or meeting_time > now() + interval '90 days' then
    raise exception 'Chọn giờ hẹn trong 90 ngày tới';
  end if;
  update public.appointments set status = 'cancelled'
    where conversation_id = thread and status = 'proposed' and meet_at <= now();
  if exists (select 1 from public.appointments where conversation_id = thread
             and status in ('proposed', 'accepted')) then
    raise exception 'Đã có lịch hẹn đang mở';
  end if;
  insert into public.appointments(conversation_id, proposer_id, place, meet_at)
    values (thread, auth.uid(), trim(location), meeting_time) returning id into result;
  return result;
end;
$$;

create or replace function public.respond_meeting(meeting uuid, action text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  slot public.appointments;
  deal public.conversations;
  item public.listings;
begin
  select * into deal from public.conversations
    where id = (select conversation_id from public.appointments where id = meeting);
  if not found or auth.uid() is null or auth.uid() not in (deal.buyer_id, deal.seller_id) then
    raise exception 'Không có quyền';
  end if;
  select * into item from public.listings where id = deal.listing_id for update;
  select * into slot from public.appointments where id = meeting for update;
  if action = 'cancel' and slot.status in ('proposed', 'accepted') then
    update public.appointments set status = 'cancelled' where id = meeting;
    if slot.status = 'accepted' and item.status = 'reserved' and not item.moderated then
      update public.listings set status = 'available' where id = item.id;
    end if;
    return;
  end if;
  if item.moderated or item.status in ('sold', 'hidden')
     or not public.can_contact(deal.buyer_id, deal.seller_id) then
    raise exception 'Giao dịch này đã đóng';
  end if;
  if action = 'accept' and slot.status = 'proposed' and slot.proposer_id <> auth.uid()
     and slot.meet_at > now() then
    if exists (select 1 from public.appointments a join public.conversations c on c.id = a.conversation_id
               where c.listing_id = item.id and a.status = 'accepted') then
      raise exception 'Món này đã có lịch hẹn được xác nhận';
    end if;
    update public.appointments set status = 'accepted' where id = meeting;
    update public.listings set status = 'reserved' where id = item.id;
  elsif action = 'complete' and slot.status = 'accepted' then
    update public.appointments set
      buyer_done = buyer_done or auth.uid() = deal.buyer_id,
      seller_done = seller_done or auth.uid() = deal.seller_id
      where id = meeting returning * into slot;
    if slot.buyer_done and slot.seller_done then
      update public.appointments set status = 'completed' where id = meeting;
      update public.listings set status = 'sold' where id = item.id;
    end if;
  else
    raise exception 'Lịch hẹn đã hết hạn hoặc trạng thái đã thay đổi';
  end if;
end;
$$;

create function public.close_listing_appointments()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  update public.appointments a set status = 'cancelled'
    from public.conversations c
    where c.id = a.conversation_id and c.listing_id = new.id
      and a.status in ('proposed', 'accepted');
  return new;
end;
$$;
revoke all on function public.close_listing_appointments() from public;
create trigger close_listing_appointments after update of status, moderated on public.listings
for each row when ((new.status in ('sold', 'hidden') or new.moderated)
  and (old.status is distinct from new.status or old.moderated is distinct from new.moderated))
execute function public.close_listing_appointments();
