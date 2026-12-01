begin;

alter table public.messages
  add column reply_to_id uuid,
  add column image_path text,
  add constraint messages_thread_reply_key unique (conversation_id, id),
  add constraint messages_reply_same_conversation
    foreign key (conversation_id, reply_to_id)
    references public.messages (conversation_id, id)
    on delete set null (reply_to_id),
  add constraint messages_no_self_reply check (reply_to_id <> id),
  add constraint messages_image_scope check (image_path is null or image_path ~
    ('^' || conversation_id::text || '/' || sender_id::text || '/' ||
      id::text || '[.](jpeg|png|webp)$'));

create index messages_reply_lookup on public.messages (conversation_id, reply_to_id)
  where reply_to_id is not null;

create table public.message_reactions (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  emoji text not null check (emoji in ('👍', '❤️', '😂', '😮', '😢', '🙏')),
  primary key (message_id, user_id)
);
alter table public.message_reactions enable row level security;
revoke all on public.message_reactions from public, anon, authenticated;
grant select, insert, delete on public.message_reactions to authenticated;
grant update(emoji) on public.message_reactions to authenticated;

create policy message_reactions_read on public.message_reactions
  for select to authenticated using (
    exists (
      select 1 from public.messages m join public.conversations c on c.id = m.conversation_id
      where m.id = message_id and (select auth.uid()) in (c.buyer_id, c.seller_id)
    )
  );
create policy message_reactions_add on public.message_reactions
  for insert to authenticated with check (
    user_id = (select auth.uid()) and exists (
      select 1 from public.messages m join public.conversations c on c.id = m.conversation_id
      where m.id = message_id and (select auth.uid()) in (c.buyer_id, c.seller_id)
        and public.can_contact(c.buyer_id, c.seller_id)
    )
  );
create policy message_reactions_change on public.message_reactions
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid()) and exists (
      select 1 from public.messages m join public.conversations c on c.id = m.conversation_id
      where m.id = message_id and (select auth.uid()) in (c.buyer_id, c.seller_id)
        and public.can_contact(c.buyer_id, c.seller_id)
    )
  );
create policy message_reactions_remove on public.message_reactions
  for delete to authenticated using (user_id = (select auth.uid()));

-- Keep the report target ID even when the owner removes the reported message.
alter table public.reports add column message_id uuid;
create unique index reports_message_once on public.reports(message_id, reporter_id)
  where message_id is not null;
create policy reports_message_scope on public.reports as restrictive
  for insert to authenticated with check (
    message_id is null or exists (
      select 1 from public.messages m join public.conversations c on c.id = m.conversation_id
      where m.id = message_id and c.listing_id = public.reports.listing_id
        and m.sender_id <> (select auth.uid())
        and (select auth.uid()) in (c.buyer_id, c.seller_id)
    )
  );
create policy messages_report_review on public.messages
  for select to authenticated using (
    (select public.has_passy_staff_permission('reports')) and exists (
      select 1 from public.reports r where r.message_id = public.messages.id
    )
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
  if hide_listing and target.message_id is not null then
    raise exception 'Báo cáo tin nhắn phải được xử lý riêng với tin đăng';
  end if;
  if hide_listing then
    update public.listings set status = 'hidden', moderated = true where id = target.listing_id;
  end if;
  update public.reports set resolved = true where id = report;
  insert into public.moderation_log(actor_id, report_id, action)
  values (auth.uid(), report, case
    when hide_listing then 'hide_listing'
    when target.message_id is not null then 'resolve_message_report'
    else 'resolve' end);
end;
$$;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('chat-attachments', 'chat-attachments', false, 5242880,
  array['image/jpeg', 'image/png', 'image/webp']);

create policy chat_attachment_upload on storage.objects
  for insert to authenticated with check (
    bucket_id = 'chat-attachments'
    and (storage.foldername(name))[2] = (select auth.uid())::text
    and exists (
      select 1 from public.conversations c
      where c.id::text = (storage.foldername(name))[1]
        and (select auth.uid()) in (c.buyer_id, c.seller_id)
        and public.can_contact(c.buyer_id, c.seller_id)
    )
  );

create policy chat_attachment_read on storage.objects
  for select to authenticated using (
    bucket_id = 'chat-attachments' and (
      (storage.foldername(name))[2] = (select auth.uid())::text
      or exists (
        select 1 from public.messages m
        where m.image_path = storage.objects.name
          and m.conversation_id::text = (storage.foldername(storage.objects.name))[1]
      )
    )
  );

create policy chat_attachment_remove_draft on storage.objects
  for delete to authenticated using (
    bucket_id = 'chat-attachments'
    and (storage.foldername(name))[2] = (select auth.uid())::text
    and not exists (select 1 from public.messages m where m.image_path = storage.objects.name)
  );
create unique index messages_image_path_lookup on public.messages (image_path)
  where image_path is not null;

commit;
