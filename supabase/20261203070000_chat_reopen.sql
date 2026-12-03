begin;

alter table public.appointments add column completed_at timestamptz;
alter table public.conversations add column reopened_at timestamptz;

create function private.stamp_appointment_completion()
returns trigger language plpgsql set search_path = '' as $$
begin
  if old.status is distinct from 'completed' and new.status = 'completed' then
    new.completed_at := now();
  end if;
  return new;
end;
$$;

create trigger stamp_appointment_completion
before update of status on public.appointments
for each row execute function private.stamp_appointment_completion();

create table public.chat_reopen_requests (
  conversation_id uuid primary key references public.conversations(id) on delete cascade,
  requester_id uuid not null references public.profiles(id) on delete cascade,
  reason text not null check (length(reason) between 5 and 500),
  requested_at timestamptz not null default now(),
  decided_at timestamptz,
  approved boolean
);
alter table public.chat_reopen_requests enable row level security;
revoke all on public.chat_reopen_requests from public, anon, authenticated;
grant select on public.chat_reopen_requests to authenticated;
create policy chat_reopen_read on public.chat_reopen_requests for select to authenticated
using (
  requester_id = (select auth.uid())
  or (select public.has_passy_staff_permission('reports'))
);

create function public.conversation_chat_locked(target uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.conversations c
    join public.appointments a on a.conversation_id = c.id
    where c.id = target and auth.uid() in (c.buyer_id, c.seller_id)
      and a.status = 'completed'
      and a.completed_at + interval '24 hours' <= now()
      and (c.reopened_at is null or c.reopened_at < a.completed_at)
  )
$$;
revoke all on function public.conversation_chat_locked(uuid) from public, anon;
grant execute on function public.conversation_chat_locked(uuid) to authenticated;

create policy chat_completed_write_guard on public.messages as restrictive
for insert to authenticated with check (not public.conversation_chat_locked(conversation_id));

create function public.request_chat_reopen(target uuid, explanation text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.conversations where id = target for update;
  if not public.conversation_chat_locked(target) then
    raise exception 'Cuộc trò chuyện chưa khóa hoặc bạn không có quyền';
  end if;
  insert into public.chat_reopen_requests (conversation_id, requester_id, reason)
    values (target, auth.uid(), trim(explanation))
  on conflict (conversation_id) do nothing;
end;
$$;
revoke all on function public.request_chat_reopen(uuid,text) from public, anon;
grant execute on function public.request_chat_reopen(uuid,text) to authenticated;

create function public.decide_chat_reopen(target uuid, approve boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not coalesce(public.has_passy_staff_permission('reports'), false) then
    raise exception 'Bạn không có quyền duyệt';
  end if;
  perform 1 from public.conversations where id = target for update;
  update public.chat_reopen_requests set decided_at = now(), approved = approve
    where conversation_id = target and decided_at is null;
  if not found then raise exception 'Yêu cầu đã được xử lý'; end if;
  if approve then
    update public.conversations set reopened_at = now() where id = target;
  end if;
end;
$$;
revoke all on function public.decide_chat_reopen(uuid,boolean) from public, anon;
grant execute on function public.decide_chat_reopen(uuid,boolean) to authenticated;

commit;
