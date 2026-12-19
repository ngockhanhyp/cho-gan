-- Passy hardening, 19/12/2026. Behaviour-preserving performance changes:
-- 1. RLS: evaluate auth.uid() and is_moderator() once per query instead of once
--    per row. The rules themselves are unchanged.
-- 2. Indexes for foreign keys used by RLS, joins and deletes.
-- 3. Realtime: publish the tables the app listens to, so chat, inbox and staff
--    counts update on change instead of polling every few seconds.
-- 4. A trigger-only function is no longer callable from the API.

-- 1. RLS initplan
alter policy appointments_read on public.appointments
  using ((EXISTS ( SELECT 1
   FROM conversations c
  WHERE ((c.id = appointments.conversation_id) AND ((( SELECT auth.uid() AS uid) = c.buyer_id) OR (( SELECT auth.uid() AS uid) = c.seller_id))))));
alter policy blocks_own on public.blocks
  using ((blocker_id = ( SELECT auth.uid() AS uid)))
  with check ((blocker_id = ( SELECT auth.uid() AS uid)));
alter policy posts_write on public.community_posts
  with check (((author_id = ( SELECT auth.uid() AS uid)) AND is_member(community_id)));
alter policy community_replies_write on public.community_replies
  with check (((author_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM community_posts p
  WHERE ((p.id = community_replies.post_id) AND is_member(p.community_id))))));
alter policy consignment_owner_insert on public.consignment_requests
  with check (((owner_id = ( SELECT auth.uid() AS uid)) AND (status = 'pending'::text) AND (agreed_sale_price IS NULL) AND (commission_amount IS NULL) AND (staff_note IS NULL)));
alter policy consignment_owner_read on public.consignment_requests
  using ((owner_id = ( SELECT auth.uid() AS uid)));
alter policy conversations_insert on public.conversations
  with check (((buyer_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM listings l
  WHERE ((l.id = conversations.listing_id) AND (l.owner_id = conversations.seller_id) AND (l.status = 'available'::text))))));
alter policy conversations_read on public.conversations
  using (((( SELECT auth.uid() AS uid) = buyer_id) OR (( SELECT auth.uid() AS uid) = seller_id)));
alter policy favorites_own on public.favorites
  using ((user_id = ( SELECT auth.uid() AS uid)))
  with check ((user_id = ( SELECT auth.uid() AS uid)));
alter policy listings_insert on public.listings
  with check ((owner_id = ( SELECT auth.uid() AS uid)));
alter policy listings_read on public.listings
  using (((status <> 'hidden'::text) OR (owner_id = ( SELECT auth.uid() AS uid))));
alter policy listings_update on public.listings
  using ((owner_id = ( SELECT auth.uid() AS uid)))
  with check ((owner_id = ( SELECT auth.uid() AS uid)));
alter policy listings_visible on public.listings
  using (((NOT moderated) OR (owner_id = ( SELECT auth.uid() AS uid)) OR ( SELECT is_moderator() AS is_moderator)));
alter policy messages_insert on public.messages
  with check (((sender_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM conversations c
  WHERE ((c.id = messages.conversation_id) AND ((( SELECT auth.uid() AS uid) = c.buyer_id) OR (( SELECT auth.uid() AS uid) = c.seller_id)))))));
alter policy messages_read on public.messages
  using ((EXISTS ( SELECT 1
   FROM conversations c
  WHERE ((c.id = messages.conversation_id) AND ((( SELECT auth.uid() AS uid) = c.buyer_id) OR (( SELECT auth.uid() AS uid) = c.seller_id))))));
alter policy profiles_insert on public.profiles
  with check ((id = ( SELECT auth.uid() AS uid)));
alter policy profiles_update on public.profiles
  using ((id = ( SELECT auth.uid() AS uid)))
  with check ((id = ( SELECT auth.uid() AS uid)));
alter policy push_subscriptions_own on public.push_subscriptions
  using ((user_id = ( SELECT auth.uid() AS uid)))
  with check ((user_id = ( SELECT auth.uid() AS uid)));
alter policy reports_insert on public.reports
  with check ((reporter_id = ( SELECT auth.uid() AS uid)));
alter policy reports_read on public.reports
  using ((reporter_id = ( SELECT auth.uid() AS uid)));
alter policy seller_map_delete_own on public.seller_map_locations
  using ((owner_id = ( SELECT auth.uid() AS uid)));
alter policy seller_map_insert_own on public.seller_map_locations
  with check ((owner_id = ( SELECT auth.uid() AS uid)));
alter policy seller_map_update_own on public.seller_map_locations
  using ((owner_id = ( SELECT auth.uid() AS uid)))
  with check ((owner_id = ( SELECT auth.uid() AS uid)));

-- 2. Foreign-key indexes
create index if not exists appointments_conversation on public.appointments(conversation_id);
create index if not exists appointments_proposer on public.appointments(proposer_id);
create index if not exists blocks_blocked on public.blocks(blocked_id);
create index if not exists chat_reopen_requester on public.chat_reopen_requests(requester_id);
create index if not exists communities_owner on public.communities(owner_id);
create index if not exists community_members_user on public.community_members(user_id);
create index if not exists community_posts_community on public.community_posts(community_id);
create index if not exists community_posts_author on public.community_posts(author_id);
create index if not exists community_replies_author on public.community_replies(author_id);
create index if not exists consignment_requests_warehouse on public.consignment_requests(warehouse_id);
create index if not exists conversations_buyer on public.conversations(buyer_id);
create index if not exists conversations_seller on public.conversations(seller_id);
create index if not exists favorites_listing on public.favorites(listing_id);
create index if not exists listings_owner on public.listings(owner_id);
create index if not exists message_reactions_user on public.message_reactions(user_id);
create index if not exists messages_sender on public.messages(sender_id);
create index if not exists moderation_log_report on public.moderation_log(report_id);
create index if not exists reports_listing on public.reports(listing_id);
create index if not exists reports_reporter on public.reports(reporter_id);
create index if not exists reviews_reviewee on public.reviews(reviewee_id);
create index if not exists reviews_reviewer on public.reviews(reviewer_id);
create index if not exists stage_map_places_seller on private.stage_map_places(seller);

-- 3. Realtime publication (Realtime applies the same RLS before sending)
do $$
declare t text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
  foreach t in array array['messages','conversations','appointments','message_reactions',
                           'consignment_requests','reports'] loop
    if not exists (select 1 from pg_publication_tables
                   where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- 4. on_signup only runs as a trigger; it never needs API access.
revoke execute on function public.on_signup() from public, anon, authenticated;
