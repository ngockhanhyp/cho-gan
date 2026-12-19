-- Full definitions of the functions that earlier migrations changed by
-- patching pg_get_functiondef() text (20261212160000, 20261212180000,
-- 20261212190000, 20261216090100). Copied from the live databases on
-- 19/12/2026, where production and passy-staging were identical. Applying this
-- file changes nothing on either database; it keeps the real source in the repo
-- so later changes edit these definitions instead of patching strings.

CREATE OR REPLACE FUNCTION private.assert_can_delegate(actor uuid, target uuid, wanted text[])
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.has_permission('staff.manage') then
    raise exception 'Không có quyền quản lý nhân sự' using errcode = '42501';
  end if;
  if target = actor then
    raise exception 'Không thể tự thay đổi quyền của chính mình' using errcode = '42501';
  end if;
  if exists (select 1 from auth.users u join public.admin_emails a on lower(a.email) = lower(u.email) where u.id = target) then
    raise exception 'Tài khoản Chủ sàn gốc không thể bị thay đổi quyền' using errcode = '42501';
  end if;
  if not private.is_root_owner() then
    if 'staff.manage' = any(private.member_permissions(target)) then
      raise exception 'Chỉ Chủ sàn gốc được thay đổi quyền của Quản trị viên cao cấp' using errcode = '42501';
    end if;
    if 'staff.manage' = any(wanted) then
      raise exception 'Chỉ Chủ sàn gốc được cấp quyền phân quyền' using errcode = '42501';
    end if;
    if exists (select 1 from unnest(wanted) w where not (w = any(private.member_permissions(actor)))) then
      raise exception 'Chỉ được cấp hoặc thu hồi quyền mà bạn đang có' using errcode = '42501';
    end if;
  end if;
end $function$
;

CREATE OR REPLACE FUNCTION public.owner_content_action(op text, target uuid, payload jsonb DEFAULT '{}'::jsonb, reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  item public.listings;
  images text[];
  photo text := payload->>'photo';
  version text;
begin
  if not public.has_permission(case when op='delete_message' then 'messages.delete' when op='delete_listing' then 'listings.delete' else 'listings.moderate' end) then
    raise exception 'Tài khoản chưa được cấp quyền thao tác này' using errcode='42501';
  end if;
  if op <> 'inspect' and length(trim(coalesce(reason,''))) not between 5 and 300 then
    raise exception 'Cần ghi lý do (5–300 ký tự)';
  end if;
  if op='delete_message' then
    delete from public.messages where id=target and conversation_id=(payload->>'thread')::uuid and admin_notice_shown;
    if not found then raise exception 'Tin nhắn không còn khả dụng'; end if;
  else
    select * into strict item from public.listings where id=target for update;
    version := md5(to_jsonb(item)::text);
    images := array_remove(array_prepend(item.image_path,item.additional_image_paths),'');
    if op='inspect' then
      return jsonb_build_object('title',item.title,'description',item.description,'price',item.price,'photos',images,'version',version);
    end if;
    if version is distinct from payload->>'version' then raise exception 'Tin đã thay đổi. Hãy mở lại.'; end if;
    case op
    when 'edit' then
      update public.listings set title=trim(payload->>'title'),description=trim(payload->>'description'),price=(payload->>'price')::bigint where id=target;
    when 'remove_photo' then
      if photo is null or not(photo=any(images)) then raise exception 'Ảnh không còn trong tin'; end if;
      images:=array_remove(images,photo);
      update public.listings set image_path=coalesce(images[1],''),additional_image_paths=coalesce(images[2:cardinality(images)],'{}') where id=target;
    when 'delete_listing' then
      delete from public.listings where id=target;
    else raise exception 'Thao tác không hợp lệ';
    end case;
  end if;
  insert into public.moderation_log(actor_id,action) values(auth.uid(),concat(op,' · ',target,' · ',trim(reason)));
  return '{}'::jsonb;
exception when foreign_key_violation then
  raise exception 'Tin có dữ liệu liên kết. Hãy dùng Ẩn tin để giữ lịch sử giao dịch.';
end; $function$
;

CREATE OR REPLACE FUNCTION public.owner_data(resource text, operation text DEFAULT 'list'::text, page_no integer DEFAULT 0, search_term text DEFAULT ''::text, record_key jsonb DEFAULT '{}'::jsonb, changes jsonb DEFAULT '{}'::jsonb, version text DEFAULT NULL::text, reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  config record;
  field text;
  row_select text;
  row_order text;
  key_filter text;
  assignments text;
  result jsonb;
  current_version text;
  search_pattern text := '%' || left(coalesce(search_term,''), 160) || '%';
  export_limit constant integer := 5000;
begin
  if not public.has_permission(case when operation in ('list','export') then 'data.export'
      when operation = 'add_moderator' then 'staff.manage' when operation = 'delete' then 'data.delete' else 'data.edit' end) then
    raise exception 'Tài khoản chưa được cấp quyền dữ liệu này' using errcode='42501';
  end if;

  select * into config from (values
    ('profiles','id','id,name,area,created_at','name,area',false),
    ('listings','id','id,title,description,price,category,area,status,accepts_offers,owner_id,created_at','title,description,price,category,area,status,accepts_offers,pickup_lat,pickup_lng',false),
    ('appointments','id','id,place,meet_at,status,buyer_done,seller_done,conversation_id,proposer_id,created_at','place,meet_at,status,buyer_done,seller_done',true),
    ('consignment_requests','id','id,title,description,asking_price,warehouse,status,agreed_sale_price,commission_amount,staff_note,contact,owner_id,created_at,updated_at','title,description,asking_price,warehouse,status,agreed_sale_price,commission_amount,staff_note,contact',true),
    ('communities','id','id,name,community_type,building_location,owner_id,created_at','name,community_type,building_location',true),
    ('community_members','community_id,user_id','community_id,user_id,joined_at','',true),
    ('community_posts','id','id,body,topic,community_id,author_id,created_at','body,topic',true),
    ('community_replies','id','id,body,post_id,author_id,created_at','body',true),
    ('reports','id','id,reason,resolved,listing_id,reporter_id,created_at','resolved',true),
    ('reviews','id','id,rating,body,appointment_id,reviewer_id,reviewee_id,created_at','rating,body',true),
    ('seller_map_locations','owner_id','owner_id,updated_at','',true),
    ('conversations','id','id,listing_id,buyer_id,seller_id,created_at','',false),
    ('favorites','user_id,listing_id','user_id,listing_id','',true),
    ('blocks','blocker_id,blocked_id','blocker_id,blocked_id','',true),
    ('moderators','user_id','user_id','',true),
    ('moderation_log','id','id,action,actor_id,report_id,created_at','',false)
  ) as c(name,keys,columns,editable,deletable) where c.name=resource;
  if not found then raise exception 'Nhóm dữ liệu không hợp lệ'; end if;

  if operation in ('export','update','delete','add_moderator')
     and length(trim(coalesce(reason,''))) not between 5 and 300 then
    raise exception 'Cần ghi lý do (5–300 ký tự)';
  end if;

  select string_agg(format('%I',col),', ') into row_order
  from unnest(string_to_array(config.keys,',')) col;
  select string_agg(format('t.%I',col),', ') into row_select
  from unnest(string_to_array(config.columns,',')) col;

  if operation in ('list','export') then
    execute format(
      'select coalesce(jsonb_agg(to_jsonb(s) order by %s),''[]''::jsonb) from
       (select %s, md5(to_jsonb(t)::text) as _version from public.%I t
        where to_jsonb(row(%s))::text ilike $1 order by %s limit $2 offset $3) s',
      row_order,row_select,config.name,row_select,row_order)
    into result using search_pattern,
      case operation when 'export' then export_limit+1 else 51 end,
      case operation when 'export' then 0 else greatest(0,coalesce(page_no,0))::bigint*50 end;
    if jsonb_array_length(result)>export_limit then
      raise exception 'Kết quả vượt 5.000 dòng. Hãy thu hẹp tìm kiếm trước khi xuất.';
    end if;
    if operation='list' then
      return jsonb_build_object('rows',result,'columns',string_to_array(config.columns,','),
        'keys',string_to_array(config.keys,','),'editable',string_to_array(config.editable,','),
        'deletable',config.deletable);
    end if;
    insert into public.moderation_log(actor_id,action)
    values(auth.uid(),concat('Xuất ',config.name,' · ',jsonb_array_length(result),' dòng · ',trim(reason)));
    return jsonb_build_object('rows',result,'columns',string_to_array(config.columns,','));
  end if;

  if operation='add_moderator' and resource='moderators' then
    insert into public.moderators(user_id) values((record_key->>'user_id')::uuid);
  elsif operation in ('update','delete') then
    select string_agg(format('t.%I = ($1->>%L)::uuid',col,col),' and ') into key_filter
    from unnest(string_to_array(config.keys,',')) col;
    execute format('select md5(to_jsonb(t)::text) from public.%I t where %s for update',config.name,key_filter)
      into current_version using record_key;
    if current_version is null or current_version is distinct from version then
      raise exception 'Bản ghi đã thay đổi hoặc đã bị xóa. Hãy tải lại.';
    end if;
    if operation='delete' and config.deletable then
      execute format('delete from public.%I t where %s',config.name,key_filter) using record_key;
    elsif operation='update' and changes <> '{}'::jsonb then
      for field in select jsonb_object_keys(changes) loop
        if not (field=any(string_to_array(config.editable,','))) then
          raise exception 'Trường % không được chỉnh sửa',field;
        end if;
        assignments := concat_ws(', ',assignments,format('%1$I = (jsonb_populate_record(null::public.%2$I,$2)).%1$I',field,config.name));
      end loop;
      if resource='consignment_requests' then
        assignments := assignments || ', updated_at = now()';
      end if;
      execute format('update public.%I t set %s where %s',config.name,assignments,key_filter)
        using record_key,changes;
    else
      raise exception 'Thao tác không hợp lệ cho nhóm này';
    end if;
  else
    raise exception 'Thao tác không hợp lệ';
  end if;
  insert into public.moderation_log(actor_id,action)
  values(auth.uid(),concat(operation,' ',config.name,' · ',record_key,' · ',trim(reason)));
  return '{}'::jsonb;
exception
  when foreign_key_violation then
    raise exception 'Dữ liệu đang có liên kết hoặc mã tham chiếu không tồn tại.';
  when check_violation or not_null_violation or invalid_text_representation or invalid_datetime_format
       or datetime_field_overflow or numeric_value_out_of_range then
    raise exception 'Giá trị nhập không hợp lệ. Kiểm tra kiểu dữ liệu và các trường bắt buộc.';
end;
$function$
;

CREATE OR REPLACE FUNCTION public.owner_import_listings(batch uuid, listings jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid := auth.uid();
  item record;
  new_id uuid;
  photo text;
  row_no int := 1;
  n int;
  digest text;
  previous private.passy_listing_imports;
begin
  if not coalesce(public.has_permission('data.import'),false) then
    raise exception 'Tài khoản chưa được cấp quyền nhập dữ liệu' using errcode='42501';
  end if;
  if batch is null or jsonb_typeof(listings) is distinct from 'array' then
    raise exception 'Lô nhập không hợp lệ';
  end if;
  n := jsonb_array_length(listings);
  if n not between 1 and 50 then raise exception 'Mỗi lô nhận từ 1 đến 50 tin'; end if;
  digest := md5(listings::text);
  insert into private.passy_listing_imports values(actor,batch,digest,n) on conflict do nothing;
  if not found then
    select * into strict previous from private.passy_listing_imports where actor_id=actor and batch_id=batch;
    if previous.payload_hash <> digest then raise exception 'Mã lô đã được dùng cho dữ liệu khác'; end if;
    return previous.listing_count;
  end if;

  for item in select * from jsonb_to_recordset(listings) as x(
    title text, description text, price bigint, category text, area text, photos text[], pickup_lat numeric, pickup_lng numeric, original_lat double precision, original_lng double precision, exact_pin boolean
  ) loop
    row_no := row_no + 1;
    if coalesce(length(trim(item.title)),0) not between 4 and 160
       or coalesce(length(trim(item.description)),0) not between 10 and 4000
       or coalesce(item.price,-1) not between 0 and 100000000000
       or not coalesce(item.category in ('Nội thất','Điện tử','Gia dụng','Sách','Thời trang','Đồ em bé','Thể thao','Khác'), false)
       or coalesce(length(trim(item.area)),0) not between 1 and 100
       or coalesce(cardinality(item.photos),0) not between 1 and 10 then
      raise exception 'Dòng % có thông tin chưa hợp lệ', row_no;
    end if;
    foreach photo in array item.photos loop
      if photo is null or photo !~ ('^'||actor::text||'/[0-9]+-[0-9]+[.](jpg|png|webp)$')
        or not exists(select 1 from storage.objects o where o.bucket_id='listing-images' and o.name=photo) then
        raise exception 'Ảnh dòng % chưa được tải vào Passy', row_no;
      end if;
    end loop;
    insert into public.listings(owner_id,title,description,price,category,area,image_path,additional_image_paths,pickup_lat,pickup_lng)
      values(actor,trim(item.title),trim(item.description),item.price,item.category,trim(item.area),
        item.photos[1],item.photos[2:10],item.pickup_lat,item.pickup_lng) returning id into new_id;
    if item.original_lat is not null or item.original_lng is not null then
      perform public.stage_set_place(new_id,item.original_lat,item.original_lng,coalesce(item.exact_pin,false));
    end if;
  end loop;
  insert into public.moderation_log(actor_id,action) values(actor,concat('Đăng hàng loạt · ',n,' tin · ',batch));
  return n;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.staff_assign_role(member uuid, role_name text, expires timestamp with time zone DEFAULT NULL::timestamp with time zone, reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid := auth.uid();
  before_access text[];
  wanted text[];
begin
  select coalesce(array_agg(permission), '{}') into wanted from private.staff_role_permissions where role_key = role_name;
  if not exists (select 1 from private.staff_roles where key = role_name) then raise exception 'Vai trò không tồn tại'; end if;
  if role_name = 'operations_admin' and not private.is_root_owner() then
    raise exception 'Chỉ Chủ sàn gốc được gán vai trò Quản trị viên cao cấp' using errcode = '42501';
  end if;
  perform private.assert_can_delegate(actor, member, wanted);
  if length(trim(coalesce(reason, ''))) not between 5 and 300 then raise exception 'Cần ghi lý do (5–300 ký tự)'; end if;
  if expires is not null and expires <= now() then raise exception 'Hạn dùng phải ở tương lai'; end if;
  perform 1 from public.profiles where id = member for update;
  if not found then raise exception 'Không tìm thấy thành viên'; end if;
  before_access := private.active_access(member);
  update private.staff_assignments set revoked_at = now(), revoked_by = actor
    where user_id = member and role_key = role_name and revoked_at is null;
  insert into private.staff_assignments(user_id, role_key, granted_by, expires_at) values (member, role_name, actor, expires);
  insert into private.staff_audit(actor_id, member_id, action, before_roles, after_roles, reason)
    values (actor, member, 'assign:' || role_name, before_access, private.active_access(member), trim(reason));
  insert into public.moderation_log(actor_id, action) values (actor, concat('Gán vai trò ', role_name, ' cho ', member, ' · ', trim(reason)));
  return jsonb_build_object('access', private.active_access(member));
end $function$
;

CREATE OR REPLACE FUNCTION public.staff_remove_market_listing(target uuid, reason text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid := auth.uid();
begin
  if actor is null or not public.has_permission('listings.delete') then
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
$function$
;
