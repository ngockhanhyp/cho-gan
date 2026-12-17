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
console.log('PASS seller create/edit, media, gift, map, ownership, lifecycle');

// Verify all legacy sources, import idempotency and radius filtering on the public pin.
await exec(`reset role;
alter table public.profiles add column name text;
grant select on public.profiles to authenticated;
create table auth.users(id uuid primary key,raw_user_meta_data jsonb);
insert into auth.users values('${uid}','{"passy_places":[{"place":{"area":"Yên Hòa","lat":21.0234567,"lng":105.7987654}}]}');
create table public.moderation_log(actor_id uuid, action text);
${read('013_owner_market.sql').split('create schema if not exists private;')[1].split('create function public.owner_import')[0]}
create or replace function public.has_permission(text) returns boolean language sql as $$select $1='data.import'$$;
insert into public.listings(owner_id,title,description,price,category,area,image_path,pickup_lat,pickup_lng)
select '${uid}',t,'Kiểm tra vị trí',10000,'Sách',area,'${uid}/100-0.jpg',x,y from (values
('Matched','Yên Hòa',21.02,105.80),('Cell','Cầu Giấy',21.02,105.79),('Area','Cầu Giấy',null,null)) v(t,area,x,y);
${read('20261217040000_location_sync.sql')}
${read('20261217041000_recover_locations.sql')}
${read('20261217042000_match_locations.sql')}`);
const q=async sql=>(await db.query(sql)).rows;
assert.deepEqual((await q('select source from private.recovered_map_pins order by source')).map(r=>r.source),
  ['area_estimate','cell_estimate','matched_estimate']);
await exec('set role authenticated');
await assert.rejects(q('select * from private.recovered_map_pins'),{code:'42501'});
const result=await q("select v->>'title' title,v->'_stagePin' pin from nearby_market_listings(21.02,105.8,3) v");
assert.equal(result.length,3);
assert.ok(result.every(row=>row.pin.kind==="legacy"));
const m=result.find(x=>x.title==='Matched').pin;
assert.notEqual(m.lat,21.0234567);
assert.equal((await q(`select * from stage_my_place('${m.id}')`)).length,0);
assert.equal((await q(`select v->>'distance_km' d from nearby_market_listings(${m.lat},${m.lng},3,'Matched') v`))[0].d,'0.0');
await exec(`select stage_set_place('${m.id}',21.0234567,105.7987654,true)`);
assert.equal((await q(`select kind from stage_map_pins(array['${m.id}'::uuid])`))[0].kind,'public');
const batch=JSON.stringify([{title:'Import',description:'Sách nhập lô',price:9000,area:'Yên Hòa',category:'Sách',photos:[uid+'/100-0.jpg'],pickup_lat:21.02,pickup_lng:105.80,original_lat:21.024321,original_lng:105.798765,exact_pin:true}]);
for(let i=0;i<2;i++)await exec(`select owner_import_listings('${id}','${batch}')`);
const bulk=await q("select v->'_stagePin' pin from nearby_market_listings(21.024321,105.798765,3,'Import') v");
assert.equal(bulk.length,1);assert.equal(bulk[0].pin.lat,21.024321);
console.log('PASS recovery, permissions, nearby distances, batch import and manual overrides');
await db.close();
