begin;

create table public.donation_campaigns (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) between 3 and 120),
  recipient text not null check (length(trim(recipient)) between 3 and 160),
  purpose text not null check (length(trim(purpose)) between 10 and 1000),
  accepted_items text not null check (length(trim(accepted_items)) between 3 and 500),
  handover text not null check (length(trim(handover)) between 3 and 500),
  is_open boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.donation_requests (
  id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null references public.donation_campaigns(id),
  donor_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  items text not null check (length(trim(items)) between 5 and 1000),
  contact text not null check (length(trim(contact)) between 5 and 160),
  policy_version integer not null check (policy_version = 1),
  status text not null default 'submitted' check (status in
    ('submitted', 'approved', 'received', 'delivered', 'declined', 'returned', 'cancelled')),
  note text not null default '' check (length(note) <= 500),
  created_at timestamptz not null default now()
);

create table public.donation_events (
  id bigint generated always as identity primary key,
  request_id uuid not null references public.donation_requests(id) on delete cascade,
  status text not null,
  note text not null,
  created_at timestamptz not null default now()
);

create index donation_requests_donor_created on public.donation_requests(donor_id, created_at desc);
create index donation_requests_campaign on public.donation_requests(campaign_id);
create index donation_events_request on public.donation_events(request_id, id);

alter table public.donation_campaigns enable row level security;
alter table public.donation_requests enable row level security;
alter table public.donation_events enable row level security;
revoke all on public.donation_campaigns, public.donation_requests, public.donation_events from public, anon, authenticated;
grant select on public.donation_campaigns to anon, authenticated;
grant insert (title, recipient, purpose, accepted_items, handover),
  update (is_open) on public.donation_campaigns to authenticated;
grant select on public.donation_requests, public.donation_events to authenticated;
grant insert (campaign_id, items, contact, policy_version),
  update (status, note) on public.donation_requests to authenticated;

create policy donation_open_campaigns on public.donation_campaigns for select
  to anon, authenticated using (is_open);
create policy donation_staff_campaigns on public.donation_campaigns for select
  to authenticated using ((select public.is_passy_owner()));
create policy donation_previous_campaigns on public.donation_campaigns for select
  to authenticated using (exists (
    select 1 from public.donation_requests r
    where r.campaign_id = donation_campaigns.id and r.donor_id = (select auth.uid())
  ));
create policy donation_create_campaign on public.donation_campaigns for insert
  to authenticated with check ((select public.is_passy_owner()));
create policy donation_update_campaign on public.donation_campaigns for update
  to authenticated using ((select public.is_passy_owner()))
  with check ((select public.is_passy_owner()));

create policy donation_read_requests on public.donation_requests for select
  to authenticated using (donor_id = (select auth.uid()) or (select public.is_passy_owner()));
create policy donation_submit_request on public.donation_requests for insert
  to authenticated with check (donor_id = (select auth.uid()));
create policy donation_update_request on public.donation_requests for update
  to authenticated using (donor_id = (select auth.uid()) or (select public.is_passy_owner()))
  with check (donor_id = (select auth.uid()) or (select public.is_passy_owner()));
create policy donation_read_event on public.donation_events for select
  to authenticated using (exists (
    select 1 from public.donation_requests r where r.id = request_id
  ));

create schema if not exists private;

create function private.guard_donation_request() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  owner_access boolean := public.is_passy_owner();
begin
  if actor is null then
    raise exception 'Cần đăng nhập.';
  end if;
  if tg_op = 'INSERT' then
    perform 1 from public.donation_campaigns
      where id = new.campaign_id and is_open for share;
    if not found then
      raise exception 'Đợt tiếp nhận đã đóng.';
    end if;
    insert into public.donation_events(request_id, status, note)
      values (new.id, new.status, new.note);
    return new;
  end if;
  if new.status is not distinct from old.status then
    raise exception 'Chọn một trạng thái mới.';
  end if;
  if not (
    (actor = old.donor_id and old.status in ('submitted', 'approved')
      and new.status = 'cancelled' and new.note = '')
    or
    (owner_access is true and length(trim(new.note)) >= 5 and (
      (old.status = 'submitted' and new.status in ('approved', 'declined'))
      or (old.status = 'approved' and new.status in ('received', 'declined'))
      or (old.status = 'received' and new.status in ('delivered', 'returned'))
    ))
  ) then
    raise exception 'Trạng thái đã thay đổi hoặc thao tác không được phép.';
  end if;
  insert into public.donation_events(request_id, status, note)
    values (new.id, new.status, new.note);
  return new;
end;
$$;

revoke all on function private.guard_donation_request() from public, anon, authenticated;
create trigger record_donation_status
after insert or update on public.donation_requests
for each row execute function private.guard_donation_request();

commit;
