-- Sửa tin đầy đủ (kể cả thêm/gỡ/đổi ảnh bìa) cho người có quyền "Ẩn và sửa tin đăng".
-- Không còn phụ thuộc quyền sửa dữ liệu thô; việc đưa tin về trạng thái "đã xóa" cần quyền xóa tin.
-- Ảnh phụ có thể nằm trong thư mục của người đã sửa tin (nhân viên không ghi được vào thư mục chủ tin),
-- nên chỉ còn kiểm đúng dạng tên tệp trong kho ảnh tin đăng.
alter table public.listings drop constraint listing_gallery_uses_owner_storage;
alter table public.listings
  add constraint listing_gallery_uses_owner_storage check (
    cardinality(additional_image_paths) <= 9
    and array_position(additional_image_paths, null) is null
    and array_to_string(additional_image_paths, ',') ~
      '^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9]+-[0-9]+(-passy-capture)?(-feed-v1)?[.](jpg|png|webp)(,|$))*$'
  );

create or replace function public.staff_update_listing(target uuid, changes jsonb, reason text, version text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  cur public.listings%rowtype;
  extra text[];
  cover text;
  p text;
  new_status text;
begin
  if not public.has_permission('listings.moderate') then
    raise exception 'Không có quyền sửa tin đăng' using errcode = '42501';
  end if;
  if length(trim(coalesce(reason, ''))) not between 5 and 300 then raise exception 'Cần ghi lý do (5–300 ký tự)'; end if;
  if jsonb_typeof(changes) is distinct from 'object' then raise exception 'Dữ liệu sửa không hợp lệ'; end if;
  if exists (select 1 from jsonb_object_keys(changes) k where k not in
    ('title','description','price','category','area','status','accepts_offers','pickup_lat','pickup_lng','image_path','additional_image_paths')) then
    raise exception 'Có trường không được phép sửa';
  end if;
  select * into cur from public.listings where id = target for update;
  if not found then raise exception 'Không tìm thấy tin đăng'; end if;
  if md5(to_jsonb(cur)::text) is distinct from version then
    raise exception 'Tin đã thay đổi hoặc đã bị xóa. Hãy tải lại.';
  end if;

  new_status := coalesce(changes->>'status', cur.status);
  if new_status not in ('available','reserved','sold','hidden') then raise exception 'Trạng thái không hợp lệ'; end if;
  if new_status = 'hidden' and cur.status <> 'hidden' and not public.has_permission('listings.delete') then
    raise exception 'Cần quyền xóa tin để chuyển tin sang đã xóa' using errcode = '42501';
  end if;

  cover := coalesce(changes->>'image_path', cur.image_path);
  if changes ? 'additional_image_paths' then
    select coalesce(array_agg(x), '{}') into extra from jsonb_array_elements_text(changes->'additional_image_paths') x;
  else
    extra := cur.additional_image_paths;
  end if;
  if changes ? 'image_path' or changes ? 'additional_image_paths' then
    if coalesce(cardinality(extra), 0) > 9 then raise exception 'Tối đa 10 ảnh mỗi tin'; end if;
    foreach p in array (array[cover] || coalesce(extra, '{}')) loop
      if p is null or length(p) = 0 or not exists (
        select 1 from storage.objects o where o.bucket_id = 'listing-images' and o.name = p) then
        raise exception 'Ảnh chưa được tải lên Passy';
      end if;
    end loop;
  end if;

  update public.listings set
    title = coalesce(trim(changes->>'title'), title),
    description = coalesce(trim(changes->>'description'), description),
    price = coalesce((changes->>'price')::bigint, price),
    category = coalesce(changes->>'category', category),
    area = coalesce(trim(changes->>'area'), area),
    status = new_status,
    accepts_offers = coalesce((changes->>'accepts_offers')::boolean, accepts_offers),
    pickup_lat = case when changes ? 'pickup_lat' then (changes->>'pickup_lat')::numeric else pickup_lat end,
    pickup_lng = case when changes ? 'pickup_lng' then (changes->>'pickup_lng')::numeric else pickup_lng end,
    image_path = cover,
    additional_image_paths = extra
  where id = target;

  insert into public.moderation_log(actor_id, action)
    values (actor, concat('Sửa tin ', target, ' · ', (select string_agg(k, ',') from jsonb_object_keys(changes) k), ' · ', trim(reason)));
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.staff_update_listing(uuid, jsonb, text, text) from public, anon;
grant execute on function public.staff_update_listing(uuid, jsonb, text, text) to authenticated;
