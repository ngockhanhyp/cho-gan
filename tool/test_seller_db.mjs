// Run from the repo root with @electric-sql/pglite 0.6.3 installed. Disposable in-memory fixtures only.
import {PGlite} from '@electric-sql/pglite';
import fs from 'node:fs';import assert from 'node:assert/strict';
const db=new PGlite();
const uid='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',other='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',id='dddddddd-dddd-4ddd-8ddd-dddddddddddd';
const read=n=>fs.readFileSync('supabase/'+n,'utf8');
const exec=q=>db.exec(q);
await exec(`create schema auth;create schema storage;create schema private;create role anon; create role authenticated;
create function auth.uid() returns uuid language sql as $$select current_setting('app.uid')::uuid$$;
create function public.has_permission(text) returns boolean language sql as $$select false$$;
create table storage.objects(bucket_id text,name text);create table public.profiles(id uuid primary key);
insert into public.profiles values('${uid}'),('${other}');
${read('001_initial.sql').split('\n').find(l=>l.startsWith('create table public.listings'))}
alter table public.listings add column moderated boolean default false;
alter table public.listings enable row level security;
${read('001_initial.sql').split('\n').filter(l=>l.startsWith('create policy listings_')).join('\n')}
grant usage on schema auth to authenticated;
grant select,insert,update(title,description,price,category,area,status) on public.listings to authenticated;
${read('009_listing_gallery.sql')}
${read('014_nearby_listings.sql').split('create function public.nearby')[0]}
grant update(pickup_lat,pickup_lng) on public.listings to authenticated;
${read('019_listing_and_consignment_media.sql').split('alter table public.consignment_requests')[0]}
${read('20261203092726_enforce_listing_lifecycle.sql').split('create function public.staff_remove')[0]} commit;
${read('20261216090000_listing_gallery_owner_folder.sql')}
${read('staging/map.sql')}
insert into storage.objects values('listing-images','${uid}/100-0.jpg'),('listing-images','${uid}/101-0.jpg'),('listing-videos','${uid}/123.mp4'),('listing-images','${other}/333-0.jpg');
set role authenticated;set app.uid='${uid}';
insert into public.listings(id,owner_id,title,description,price,category,area,image_path,pickup_lat,pickup_lng) values('${id}','${uid}','Bàn học','Mô tả bàn học',12000,'Nội thất','Hà Nội','${uid}/100-0.jpg',21.02,105.80)`);
const change=s=>exec('update public.listings set '+s);
await assert.rejects(change('accepts_offers=true'),{code:'42501'});
console.log('Reproduced missing grant');
await exec('reset role;'+read('20261217030000_seller_edit_media.sql')+'set role authenticated;');
await change(`accepts_offers=true, image_path='${uid}/101-0.jpg', additional_image_paths=array['${uid}/100-0.jpg'],video_path='${uid}/123.mp4',title='Ghế gỗ',price=22000`);
await exec(`select public.stage_set_place('${id}',21.02345678,105.79876543,true)`);
const pin=async()=> (await db.query(`select * from stage_map_pins(array['${id}'::uuid])`)).rows[0];
assert.equal((await pin()).lat,21.02345678);
await exec(`select public.stage_set_place('${id}',21.02345678,105.79876543,false)`);
assert.equal((await pin()).kind,'near');
assert.deepEqual(await pin(),await pin());
await change(`video_path=null, price=0,accepts_offers=false,additional_image_paths='{}'`);
await assert.rejects(change(`image_path='${other}/333-0.jpg'`),{code:'42501'});
await assert.rejects(change(`additional_image_paths=array['${other}/333-0.jpg']`),{code:'42501'});
await assert.rejects(change(`video_path='${other}/123.mp4'`));
await assert.rejects(change("status='sold'"),{code:'42501'});
await exec(`set app.uid='${other}'`);
assert.equal((await db.query('update public.listings set price=999 returning id')).rows.length,0);
assert.equal((await db.query(`select * from stage_my_place('${id}')`)).rows.length,0);
await exec(`set app.uid='${uid}'`);
await change("status='hidden'");
await assert.rejects(change('price=30'),{code:'42501'});
console.log('PASS seller create/edit, media, gift, map, ownership, lifecycle');await db.close();
