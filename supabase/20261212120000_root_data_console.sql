-- Dữ liệu gốc: màn hình cho chủ sàn xem, sửa, xóa mọi bảng của ứng dụng.
-- An toàn: chỉ chủ sàn gốc; chỉ schema public; không có ô chạy SQL tự do;
-- mọi thay đổi ghi nhật ký trước/sau; mọi dòng bị xóa nằm trong thùng rác và khôi phục được.

create table if not exists private.data_changes (
  id bigserial primary key,
  table_name text not null,
  pk jsonb,
  op text not null check (op in ('insert','update','delete','restore')),
  before jsonb,
  after jsonb,
  reason text,
  actor uuid,
  created_at timestamptz not null default now()
);
create table if not exists private.data_trash (
  id bigserial primary key,
  table_name text not null,
  pk jsonb,
  row_data jsonb not null,
  reason text,
  deleted_by uuid,
  deleted_at timestamptz not null default now(),
  restored_at timestamptz
);
alter table private.data_changes enable row level security;
alter table private.data_trash enable row level security;
revoke all on private.data_changes, private.data_trash from public, anon, authenticated;

create or replace function private.root_guard() returns void
language plpgsql stable security definer set search_path = public, private as $$
begin
  if not private.is_root_owner() then
    raise exception 'Chỉ chủ sàn gốc được dùng màn hình dữ liệu gốc.' using errcode = '42501';
  end if;
end $$;

-- Bảng hợp lệ: bảng thật trong public.
create or replace function private.root_table(p_table text) returns text
language plpgsql stable security definer set search_path = public, private as $$
begin
  if not exists (
    select 1 from information_schema.tables
    where table_schema = 'public' and table_name = p_table and table_type = 'BASE TABLE') then
    raise exception 'Không có bảng %', p_table;
  end if;
  return format('public.%I', p_table);
end $$;

create or replace function private.root_pk_cols(p_table text) returns text[]
language sql stable security definer set search_path = public, private as $$
  select coalesce(array_agg(a.attname order by array_position(i.indkey::int2[], a.attnum)), '{}')
  from pg_index i join pg_attribute a on a.attrelid = i.indrelid and a.attnum = any(i.indkey)
  where i.indrelid = format('public.%I', p_table)::regclass and i.indisprimary
$$;

create or replace function private.root_pk_where(p_table text, p_pk jsonb) returns text
language plpgsql stable security definer set search_path = public, private as $$
declare cols text[] := private.root_pk_cols(p_table); c text; parts text[] := '{}';
begin
  if cardinality(cols) = 0 then raise exception 'Bảng % không có khóa chính nên không sửa được.', p_table; end if;
  foreach c in array cols loop
    if p_pk is null or not p_pk ? c then raise exception 'Thiếu khóa %', c; end if;
    parts := parts || format('%I::text = %L', c, p_pk ->> c);
  end loop;
  return array_to_string(parts, ' and ');
end $$;

create or replace function public.root_data_tables() returns jsonb
language plpgsql security definer set search_path = public, private as $$
declare r record; n bigint; out jsonb := '[]';
begin
  perform private.root_guard();
  for r in select table_name from information_schema.tables
           where table_schema = 'public' and table_type = 'BASE TABLE' order by table_name loop
    execute format('select count(*) from public.%I', r.table_name) into n;
    out := out || jsonb_build_object('table', r.table_name, 'rows', n);
  end loop;
  return out;
end $$;

create or replace function public.root_data_rows(p_table text, p_page int default 0, p_search text default '')
returns jsonb language plpgsql security definer set search_path = public, private as $$
declare t text; total bigint; rows jsonb; cols jsonb; pk text[]; filt text := 'true'; ord text;
begin
  perform private.root_guard();
  t := private.root_table(p_table);
  pk := private.root_pk_cols(p_table);
  if coalesce(trim(p_search), '') <> '' then filt := format('x::text ilike %L', '%' || trim(p_search) || '%'); end if;
  ord := case when cardinality(pk) > 0 then (select string_agg(format('x.%I desc', c), ', ') from unnest(pk) c) else '1' end;
  execute format('select count(*) from %s x where %s', t, filt) into total;
  execute format('select coalesce(jsonb_agg(to_jsonb(s)), ''[]'') from (select x.* from %s x where %s order by %s limit 25 offset %s) s',
    t, filt, ord, greatest(p_page, 0) * 25) into rows;
  select coalesce(jsonb_agg(jsonb_build_object('name', column_name, 'type', data_type,
    'nullable', is_nullable = 'YES', 'generated', is_generated = 'ALWAYS' or column_default like 'nextval%')
    order by ordinal_position), '[]')
  into cols from information_schema.columns where table_schema = 'public' and table_name = p_table;
  return jsonb_build_object('columns', cols, 'pk', to_jsonb(pk), 'total', total, 'rows', rows);
end $$;

create or replace function public.root_data_save(p_table text, p_pk jsonb, p_values jsonb, p_reason text)
returns jsonb language plpgsql security definer set search_path = public, private as $$
declare t text; before_row jsonb; after_row jsonb; sets text; cols text; vals text; op text;
begin
  perform private.root_guard();
  t := private.root_table(p_table);
  if coalesce(trim(p_reason), '') = '' then raise exception 'Cần ghi lý do thay đổi.'; end if;
  if p_values is null or p_values = '{}'::jsonb then raise exception 'Không có giá trị nào để lưu.'; end if;
  if p_pk is null or p_pk = '{}'::jsonb then
    op := 'insert';
    select string_agg(format('%I', k), ', '), string_agg(format('(jsonb_populate_record(null::%s, %L)).%I', t, p_values, k), ', ')
      into cols, vals from jsonb_object_keys(p_values) k;
    execute format('insert into %s (%s) values (%s) returning to_jsonb(%s.*)', t, cols, vals, t) into after_row;
  else
    op := 'update';
    execute format('select to_jsonb(x) from %s x where %s', t, private.root_pk_where(p_table, p_pk)) into before_row;
    if before_row is null then raise exception 'Không tìm thấy dòng cần sửa.'; end if;
    select string_agg(format('%I = (jsonb_populate_record(null::%s, %L)).%I', k, t, p_values, k), ', ')
      into sets from jsonb_object_keys(p_values) k;
    execute format('update %s set %s where %s returning to_jsonb(%s.*)', t, sets, private.root_pk_where(p_table, p_pk), t) into after_row;
  end if;
  insert into private.data_changes(table_name, pk, op, before, after, reason, actor)
    values (p_table, coalesce(p_pk, '{}'::jsonb), op, before_row, after_row, p_reason, auth.uid());
  return after_row;
end $$;

create or replace function public.root_data_delete(p_table text, p_pk jsonb, p_reason text)
returns jsonb language plpgsql security definer set search_path = public, private as $$
declare t text; old_row jsonb; trash_id bigint;
begin
  perform private.root_guard();
  t := private.root_table(p_table);
  if coalesce(trim(p_reason), '') = '' then raise exception 'Cần ghi lý do xóa.'; end if;
  execute format('select to_jsonb(x) from %s x where %s', t, private.root_pk_where(p_table, p_pk)) into old_row;
  if old_row is null then raise exception 'Không tìm thấy dòng cần xóa.'; end if;
  insert into private.data_trash(table_name, pk, row_data, reason, deleted_by)
    values (p_table, p_pk, old_row, p_reason, auth.uid()) returning id into trash_id;
  execute format('delete from %s where %s', t, private.root_pk_where(p_table, p_pk));
  insert into private.data_changes(table_name, pk, op, before, after, reason, actor)
    values (p_table, p_pk, 'delete', old_row, null, p_reason, auth.uid());
  return jsonb_build_object('trash_id', trash_id);
end $$;

create or replace function public.root_data_restore(p_trash_id bigint)
returns jsonb language plpgsql security definer set search_path = public, private as $$
declare tr private.data_trash; t text; after_row jsonb;
begin
  perform private.root_guard();
  select * into tr from private.data_trash where id = p_trash_id and restored_at is null;
  if not found then raise exception 'Mục này không còn trong thùng rác.'; end if;
  t := private.root_table(tr.table_name);
  execute format('insert into %s select * from jsonb_populate_record(null::%s, %L) returning to_jsonb(%s.*)', t, t, tr.row_data, t) into after_row;
  update private.data_trash set restored_at = now() where id = p_trash_id;
  insert into private.data_changes(table_name, pk, op, before, after, reason, actor)
    values (tr.table_name, tr.pk, 'restore', null, after_row, 'Khôi phục từ thùng rác', auth.uid());
  return after_row;
end $$;

create or replace function public.root_data_trash_list() returns jsonb
language plpgsql security definer set search_path = public, private as $$
begin
  perform private.root_guard();
  return coalesce((select jsonb_agg(to_jsonb(t) order by t.deleted_at desc)
    from (select id, table_name, pk, row_data, reason, deleted_at from private.data_trash
          where restored_at is null order by deleted_at desc limit 100) t), '[]');
end $$;

create or replace function public.root_data_changes_list(p_page int default 0) returns jsonb
language plpgsql security definer set search_path = public, private as $$
begin
  perform private.root_guard();
  return coalesce((select jsonb_agg(to_jsonb(c)) from (
    select id, table_name, pk, op, before, after, reason, created_at from private.data_changes
    order by id desc limit 30 offset greatest(p_page, 0) * 30) c), '[]');
end $$;

revoke all on function public.root_data_tables(), public.root_data_rows(text,int,text),
  public.root_data_save(text,jsonb,jsonb,text), public.root_data_delete(text,jsonb,text),
  public.root_data_restore(bigint), public.root_data_trash_list(), public.root_data_changes_list(int)
  from public, anon;
grant execute on function public.root_data_tables(), public.root_data_rows(text,int,text),
  public.root_data_save(text,jsonb,jsonb,text), public.root_data_delete(text,jsonb,text),
  public.root_data_restore(bigint), public.root_data_trash_list(), public.root_data_changes_list(int)
  to authenticated;
revoke all on function private.root_guard(), private.root_table(text), private.root_pk_cols(text), private.root_pk_where(text,jsonb) from public, anon, authenticated;
