-- Sửa lỗ hổng từ 20261213050000: ràng buộc ảnh phụ chỉ còn kiểm dạng tên tệp,
-- nên người bán có thể gắn ảnh nằm trong thư mục của người khác vào tin của mình.
-- Ảnh phụ mới thêm phải nằm trong thư mục của chủ tin. Riêng nhân viên có quyền
-- "Ẩn và sửa tin đăng" được dùng ảnh trong thư mục của chính mình (sửa tin hộ).
-- Ảnh đã có sẵn trong tin không bị kiểm lại, nên dữ liệu cũ không bị ảnh hưởng.
create or replace function private.listing_gallery_owner_folder()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  p text;
  folder text;
  actor uuid := auth.uid();
begin
  if actor is null then return new; end if; -- máy chủ (service role) và tác vụ nội bộ
  foreach p in array coalesce(new.additional_image_paths, '{}') loop
    if tg_op = 'UPDATE' and p = any(coalesce(old.additional_image_paths, '{}')) then continue; end if;
    folder := split_part(p, '/', 1);
    if folder = new.owner_id::text then continue; end if;
    if folder = actor::text and public.has_permission('listings.moderate') then continue; end if;
    raise exception 'Ảnh phải nằm trong thư mục của chủ tin' using errcode = '42501';
  end loop;
  return new;
end $$;

drop trigger if exists listing_gallery_owner_folder on public.listings;
create trigger listing_gallery_owner_folder
  before insert or update of additional_image_paths on public.listings
  for each row execute function private.listing_gallery_owner_folder();
