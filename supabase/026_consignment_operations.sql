alter table public.consignment_requests
  drop constraint consignment_requests_status_check,
  add constraint consignment_requests_status_check check (
    status in ('pending','reviewing','needs_info','offered','accepted','received','listed','sold','paid','rejected','return_pending','returned','cancelled')
  );

create table public.consignment_operations (
  request_id uuid primary key references public.consignment_requests(id) on delete cascade,
  listing_id uuid unique references public.listings(id) on delete restrict,
  sale_amount bigint check (sale_amount > 0),
  commission bigint check (commission >= 0 and commission <= 450000 and commission <= sale_amount),
  seller_expense bigint check (seller_expense >= 0 and seller_expense <= sale_amount - commission),
  paid_amount bigint check (paid_amount = sale_amount - commission - seller_expense),
  sold_at timestamptz,
  paid_at timestamptz
);

alter table public.consignment_operations enable row level security;
grant select on public.consignment_operations to authenticated;
create policy consignment_operations_read on public.consignment_operations
  for select to authenticated using (
    exists (select 1 from public.consignment_requests r where r.id = request_id)
  );

create table private.consignment_receipts (
  request_id uuid not null references public.consignment_operations(request_id) on delete cascade,
  kind text not null check (kind in ('sale','payout')),
  reference text not null check (length(reference) between 3 and 120),
  expense_note text,
  actor_id uuid not null,
  recorded_at timestamptz not null default now(),
  primary key (request_id, kind),
  unique (kind, reference)
);
alter table private.consignment_receipts enable row level security;

create function private.operate_consignment(
  target uuid, expected text, action text, payload jsonb
) returns void language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  staff boolean := public.has_passy_staff_permission('consignments');
  item public.consignment_requests;
  ledger public.consignment_operations;
  next text;
  message text := trim(coalesce(payload->>'note',''));
  reference_code text := trim(coalesce(payload->>'reference',''));
  amount bigint;
  fee_amount bigint;
  expense bigint;
  cover text := payload->>'image_path';
  listing uuid;
  latitude double precision := (payload->>'latitude')::double precision;
  longitude double precision := (payload->>'longitude')::double precision;
  public_title text := trim(coalesce(payload->>'title',''));
  public_description text := trim(coalesce(payload->>'description',''));
  public_area text := trim(coalesce(payload->>'area',''));
  public_category text := trim(coalesce(payload->>'category',''));
begin
  if actor is null then raise exception 'Cần đăng nhập' using errcode = '42501'; end if;
  select * into item from public.consignment_requests where id = target for update;
  if not found or (not staff and item.owner_id <> actor) then
    raise exception 'Không có quyền xử lý yêu cầu' using errcode = '42501';
  end if;
  if item.status is distinct from expected then raise exception 'Trạng thái đã thay đổi. Hãy tải lại.'; end if;

  next := case
    when action = 'supplement' and item.owner_id = actor and expected = 'needs_info' then 'pending'
    when action = 'cancel' and item.owner_id = actor and expected in ('pending','reviewing','needs_info','offered','accepted') then 'cancelled'
    when staff and action = 'approve' and expected in ('pending','reviewing','needs_info','offered') then 'accepted'
    when staff and action = 'request_info' and expected in ('pending','reviewing','offered') then 'needs_info'
    when staff and action = 'reject' and expected in ('pending','reviewing','needs_info','offered','accepted') then 'rejected'
    when staff and action = 'receive' and expected = 'accepted' then 'received'
    when staff and action = 'publish' and expected = 'received' then 'listed'
    when staff and action = 'sold' and expected in ('listed','sold') and not exists (
      select 1 from public.consignment_operations where request_id = target and sold_at is not null
    ) then 'sold'
    when staff and action = 'payout' and expected = 'sold' then 'paid'
    when staff and action = 'return' and expected in ('received','listed') then 'return_pending'
    when staff and action = 'returned' and expected = 'return_pending' then 'returned'
  end;
  if next is null then raise exception 'Bước xử lý không hợp lệ'; end if;
  if length(message) > 500 or (action in ('supplement','request_info','reject','receive','return','returned') and length(message) < 3) then
    raise exception 'Nhập ghi chú từ 3 đến 500 ký tự';
  end if;

  if action = 'approve' then
    amount := coalesce(item.asking_price, item.agreed_sale_price);
    if amount is null or amount not between 1 and 999999999999 then raise exception 'Yêu cầu người gửi bổ sung giá bán'; end if;
    fee_amount := least(amount, 450000, case when amount < 60000 then 18000
      when amount <= 130000 then 28000 else (amount + 2) / 4 end);
  elsif action = 'publish' then
    amount := coalesce(item.agreed_sale_price, item.asking_price);
    if amount is null or amount <= 0 then raise exception 'Thiếu giá bán đã thống nhất'; end if;
    if length(public_title) not between 4 and 160 or length(public_description) not between 10 and 4000
      or length(public_area) not between 2 and 160 or length(public_category) not between 2 and 80
      or latitude is null or longitude is null or latitude not between -90 and 90
      or longitude not between -180 and 180 then
      raise exception 'Kiểm tra tên, mô tả, danh mục và địa điểm công khai';
    end if;
    if cover is null or split_part(cover, '/', 1) <> actor::text or not exists (
      select 1 from storage.objects o where o.bucket_id = 'listing-images' and o.name = cover
    ) then raise exception 'Hãy tải ảnh riêng dùng cho bài công khai'; end if;
    insert into public.listings(owner_id,title,description,price,category,area,image_path,pickup_lat,pickup_lng)
      values(actor,public_title,public_description,amount,public_category,public_area,cover,latitude,longitude)
      returning id into listing;
    insert into public.consignment_operations(request_id,listing_id) values(target,listing);
  elsif action = 'supplement' then
    amount := (payload->>'amount')::bigint;
    if amount is null or amount not between 1 and 999999999999 then raise exception 'Nhập giá bán hợp lệ'; end if;
  elsif action = 'sold' then
    amount := (payload->>'amount')::bigint;
    expense := coalesce((payload->>'expense')::bigint, 0);
    if amount is null or amount not between 1 and 999999999999 or expense < 0
      or length(reference_code) not between 3 and 120 or (expense > 0 and length(message) < 3) then
      raise exception 'Kiểm tra tiền thực thu, chi phí và mã chứng từ';
    end if;
    fee_amount := least(amount,450000,case when amount < 60000 then 18000
      when amount <= 130000 then 28000 else (amount + 2) / 4 end);
    if expense > amount - fee_amount then raise exception 'Chi phí vượt tiền còn lại của người gửi'; end if;
    insert into public.consignment_operations(request_id,sale_amount,commission,seller_expense,sold_at)
      values(target,amount,fee_amount,expense,now())
      on conflict (request_id) do update set sale_amount = excluded.sale_amount,
        commission = excluded.commission, seller_expense = excluded.seller_expense, sold_at = excluded.sold_at
      returning * into ledger;
    update public.listings set status = 'sold' where id = ledger.listing_id;
    insert into private.consignment_receipts(request_id,kind,reference,expense_note,actor_id)
      values(target,'sale',reference_code,nullif(message,''),actor);
    message := case when expense > 0 then 'Đã ghi nhận khoản chi có chứng từ.' else '' end;
  elsif action = 'payout' then
    if not public.is_passy_owner() then raise exception 'Chỉ chủ Passy xác nhận chi trả' using errcode = '42501'; end if;
    select * into ledger from public.consignment_operations where request_id = target;
    if ledger.sold_at is null or (payload->>'amount')::bigint is distinct from ledger.sale_amount - ledger.commission - ledger.seller_expense
      or length(reference_code) not between 3 and 120 then raise exception 'Kiểm tra số tiền khớp đối soát và mã chuyển khoản'; end if;
    update public.consignment_operations set paid_amount = (payload->>'amount')::bigint, paid_at = now()
      where request_id = target;
    insert into private.consignment_receipts(request_id,kind,reference,actor_id)
      values(target,'payout',reference_code,actor);
    message := 'Passy đã đối soát tiền trả người gửi.';
  elsif action = 'return' then
    update public.listings set status = 'hidden' where id = (
      select listing_id from public.consignment_operations where request_id = target
    );
  end if;

  update public.consignment_requests set status = next, updated_at = now(),
    asking_price = case when action = 'supplement' and payload->>'amount' is not null then (payload->>'amount')::bigint else item.asking_price end,
    agreed_sale_price = case when action = 'approve' then amount else item.agreed_sale_price end,
    commission_amount = case when action = 'approve' then fee_amount else item.commission_amount end,
    staff_note = case when action in ('request_info','reject') then message else item.staff_note end
  where id = target;
  insert into public.consignment_events(request_id,status,note) values(target,next,message);
  if staff and action not in ('supplement','cancel') then
    insert into public.moderation_log(actor_id,action) values(actor,concat('Ký gửi ',target,' · ',expected,' → ',next));
  end if;
end;
$$;

-- Expose only the checked operation; keep all receipt data in the private schema.
create function public.operate_consignment(target uuid, expected text, action text, payload jsonb)
returns void language sql security definer set search_path = '' as $$
  select private.operate_consignment(target, expected, action, payload);
$$;
revoke all on function private.operate_consignment(uuid,text,text,jsonb),
  public.operate_consignment(uuid,text,text,jsonb) from public, anon, authenticated;
grant execute on function public.operate_consignment(uuid,text,text,jsonb) to authenticated;
revoke update on public.consignment_requests from authenticated;
revoke execute on function public.advance_consignment(uuid,text,text,text,bigint,bigint) from authenticated;

create function public.consignment_receipt_log(target uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.has_passy_staff_permission('consignments') then
    raise exception 'Không có quyền xem chứng từ' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'kind', kind, 'reference', reference, 'expense_note', expense_note, 'recorded_at', recorded_at
    ) order by recorded_at desc)
      from private.consignment_receipts
      where request_id = target and (kind = 'sale' or public.is_passy_owner())
  ), '[]'::jsonb);
end;
$$;
revoke all on function public.consignment_receipt_log(uuid) from public, anon;
grant execute on function public.consignment_receipt_log(uuid) to authenticated;
