create table private.passy_staff_grants (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  permissions text[] not null check (
    cardinality(permissions) > 0
    and permissions <@ array['reports', 'consignments', 'passy_badge']::text[]
  )
);
alter table private.passy_staff_grants enable row level security;

create function public.has_passy_staff_permission(permission text)
returns boolean language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null
    and permission in ('reports', 'consignments', 'passy_badge')
    and (public.is_moderator() or exists (
      select 1 from private.passy_staff_grants g
      where g.user_id = auth.uid() and (permission = 'passy_badge' or permission = any(g.permissions))
    ));
$$;

create function public.passy_staff_summary()
returns jsonb language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'owner', public.is_passy_owner(),
    'reports', permissions.reports,
    'consignments', permissions.consignments,
    'passy_badge', public.has_passy_staff_permission('passy_badge'),
    'pending_reports', case when permissions.reports then (
      select count(*) from public.reports where not resolved
    ) else 0 end,
    'pending_consignments', case when permissions.consignments then (
      select count(*) from public.consignment_requests where status in ('pending', 'reviewing')
    ) else 0 end
  )
  from (select public.has_passy_staff_permission('reports') as reports,
               public.has_passy_staff_permission('consignments') as consignments) permissions;
$$;

create function public.owner_member_permissions(member_id uuid, requested text[] default null)
returns text[] language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  selected text[];
begin
  if actor is null or not public.is_passy_owner() then
    raise exception 'Chỉ quản trị viên cấp cao có thể ủy quyền' using errcode = '42501';
  end if;
  if exists (
    select 1 from auth.users u join public.admin_emails a on lower(u.email) = lower(a.email)
    where u.id = member_id and u.email_confirmed_at is not null
  ) then
    raise exception 'Tài khoản này đã có toàn quyền quản trị';
  end if;
  if requested is null then
    if exists (select 1 from public.moderators where user_id = member_id) then
      return array['reports', 'consignments', 'passy_badge'];
    end if;
    return coalesce((select permissions from private.passy_staff_grants where user_id = member_id), '{}');
  end if;

  if cardinality(requested) > 3 or not (requested <@ array['reports', 'consignments', 'passy_badge']::text[]) then
    raise exception 'Quyền ủy quyền không hợp lệ';
  end if;
  perform 1 from public.profiles where id = member_id for update;
  if not found then raise exception 'Không tìm thấy thành viên'; end if;
  select coalesce(array_agg(distinct permission order by permission), '{}') into selected
  from unnest(requested) permission;

  delete from public.moderators where user_id = member_id;
  if cardinality(selected) = 0 then
    delete from private.passy_staff_grants where user_id = member_id;
  else
    insert into private.passy_staff_grants(user_id, permissions) values (member_id, selected)
    on conflict (user_id) do update set permissions = excluded.permissions;
  end if;
  insert into public.moderation_log(actor_id, action)
  values (actor, concat('Ủy quyền ', member_id, ' · ', case when cardinality(selected) = 0
    then 'Thu hồi tất cả' else array_to_string(selected, ', ') end));
  return selected;
end;
$$;

revoke all on function public.has_passy_staff_permission(text),
  public.passy_staff_summary(), public.owner_member_permissions(uuid,text[]) from public, anon;
grant execute on function public.has_passy_staff_permission(text),
  public.passy_staff_summary(), public.owner_member_permissions(uuid,text[]) to authenticated;

alter policy reports_moderator on public.reports
  using ((select public.has_passy_staff_permission('reports')));
alter policy consignment_staff_read on public.consignment_requests
  using ((select public.has_passy_staff_permission('consignments')));
alter policy consignment_staff_update on public.consignment_requests
  using ((select public.has_passy_staff_permission('consignments')))
  with check ((select public.has_passy_staff_permission('consignments')));
revoke update on public.consignment_requests from authenticated;
grant update(status, agreed_sale_price, commission_amount, staff_note)
  on public.consignment_requests to authenticated;

alter policy passy_media_select on storage.objects using (
  bucket_id in ('listing-videos', 'consignment-media')
  and ((storage.foldername(name))[1] = (select auth.uid())::text
    or (bucket_id = 'consignment-media'
      and (select public.has_passy_staff_permission('consignments'))))
);

create or replace function public.resolve_report(report uuid, hide_listing boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  target public.reports;
begin
  if not public.has_passy_staff_permission('reports') then
    raise exception 'Tài khoản chưa được cấp quyền xử lý báo cáo' using errcode = '42501';
  end if;
  select * into target from public.reports where id = report for update;
  if not found then raise exception 'Không tìm thấy báo cáo'; end if;
  if target.resolved then return; end if;
  if hide_listing then
    update public.listings set status = 'hidden', moderated = true where id = target.listing_id;
  end if;
  update public.reports set resolved = true where id = report;
  insert into public.moderation_log(actor_id, report_id, action)
  values (auth.uid(), report, case when hide_listing then 'hide_listing' else 'resolve' end);
end;
$$;

create or replace function private.set_listing_passy_handled()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    new.handled_by_passy := coalesce(new.owner_id = auth.uid(), false)
      and case when auth.uid() is not null then public.has_passy_staff_permission('passy_badge') else false end;
  elsif new.owner_id is distinct from old.owner_id then
    new.handled_by_passy := false;
  else
    new.handled_by_passy := old.handled_by_passy;
  end if;
  return new;
end;
$$;
