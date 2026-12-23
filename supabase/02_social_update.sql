-- =====================================================================
--  RexolveX : social feed update + demo posts
--  Run after rexolvex_schema.txt. SQL Editor > new query > paste all > Run
--  Safe to run again: it only resets the demo posts.
-- =====================================================================

-- ---------- 1. Usernames ----------------------------------------------
alter table public.profiles add column if not exists username text;

create or replace function private.free_username(p_wanted text) returns text
language plpgsql security definer set search_path = '' as $$
declare u text := lower(coalesce(p_wanted, ''));
begin
  if u !~ '^[a-z0-9_.]{3,20}$' or u ~ '(admin|rexolvex|official)' then u := 'user' || (10000 + floor(random() * 90000))::int; end if;
  while exists (select 1 from public.profiles where username = u) loop
    u := left(u, 14) || (1000 + floor(random() * 9000))::int;
  end loop;
  return u;
end $$;

do $$ declare p record; begin
  for p in select id from public.profiles where username is null loop
    update public.profiles set username = private.free_username(null) where id = p.id;
  end loop;
end $$;
alter table public.profiles alter column username set not null;
create unique index if not exists profiles_username_key on public.profiles (username);

create or replace function private.on_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles(id, full_name, email, city_id, username)
  values (new.id, left(coalesce(new.raw_user_meta_data->>'full_name', ''), 80), coalesce(new.email, ''),
          (select id from public.cities where id::text = new.raw_user_meta_data->>'city_id'),
          private.free_username(new.raw_user_meta_data->>'username'));
  return new;
end $$;

create or replace function public.username_free(p_username text) returns boolean
language sql stable security definer set search_path = '' as
$$ select lower(p_username) ~ '^[a-z0-9_.]{3,20}$' and lower(p_username) !~ '(admin|rexolvex|official)'
     and not exists (select 1 from public.profiles where username = lower(p_username) and id is distinct from auth.uid()) $$;

drop function if exists public.update_my_profile(text, int, boolean, boolean);
create or replace function public.update_my_profile(p_name text, p_username text, p_city int, p_notify_status boolean, p_notify_reminders boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if length(trim(p_name)) < 2 then raise exception 'Please enter your name.'; end if;
  if lower(p_username) is distinct from (select username from public.profiles where id = auth.uid()) and not public.username_free(p_username) then
    raise exception 'This username is taken or not allowed. Use 3 to 20 letters, numbers, dots or underscores.'; end if;
  update public.profiles set full_name = left(trim(p_name), 80), username = lower(p_username), city_id = p_city,
    notify_status = p_notify_status, notify_reminders = p_notify_reminders where id = auth.uid();
end $$;

-- ---------- 2. Public picture (only when the citizen turns it on) -----
alter table public.complaints add column if not exists show_photo boolean not null default false;

create or replace function private.can_read_file(p_path text) returns boolean
language sql stable security definer set search_path = '' as
$$ select coalesce(private.is_staff(), false)
     or coalesce(split_part(p_path, '/', 1) = auth.uid()::text, false)
     or exists (select 1 from public.complaint_proofs f join public.complaints c on c.id = f.complaint_id
          where f.path = p_path and ((f.kind = 'resolution' and c.user_id = auth.uid())
             or (f.kind = 'proof' and c.show_photo and c.review_status = 'approved' and f.created_at <= c.reviewed_at))) $$;
drop policy if exists "rexolvex public pictures" on storage.objects;
create policy "rexolvex public pictures" on storage.objects for select to anon
  using (bucket_id = 'proofs' and private.can_read_file(name));

-- ---------- 3. Comments -----------------------------------------------
create table if not exists public.comments (
  id bigserial primary key,
  complaint_id uuid not null references public.complaints(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (length(trim(body)) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists comments_complaint on public.comments (complaint_id);
alter table public.comments enable row level security;
revoke all on public.comments from anon, authenticated;
grant select, insert, delete on public.comments to authenticated;
grant usage on sequence public.comments_id_seq to authenticated;

create or replace function private.can_comment(p_complaint uuid) returns boolean
language sql stable security definer set search_path = '' as
$$ select private.my_role() is not null and exists (select 1 from public.complaints where id = p_complaint and review_status = 'approved') $$;
drop policy if exists "read own comments" on public.comments;
create policy "read own comments" on public.comments for select to authenticated using (user_id = auth.uid() or private.is_staff());
drop policy if exists "write comments" on public.comments;
create policy "write comments" on public.comments for insert to authenticated with check (user_id = auth.uid() and private.can_comment(complaint_id));
drop policy if exists "delete comments" on public.comments;
create policy "delete comments" on public.comments for delete to authenticated using (user_id = auth.uid() or private.is_staff());

create or replace function private.on_comment() returns trigger
language plpgsql security definer set search_path = '' as $$
declare owner uuid;
begin
  if tg_when = 'BEFORE' then
    new.created_at := now();
    if (select count(*) from public.comments where user_id = new.user_id and created_at > now() - interval '1 hour') >= 30 then
      raise exception 'You are commenting too fast. Please try again later.'; end if;
    return new;
  end if;
  select user_id into owner from public.complaints where id = new.complaint_id;
  if owner <> new.user_id then
    perform private.notify(owner, new.complaint_id, 'New comment',
      '@' || (select username from public.profiles where id = new.user_id) || ': ' || left(new.body, 120));
  end if;
  return null;
end $$;
drop trigger if exists before_comment on public.comments;
create trigger before_comment before insert on public.comments for each row execute function private.on_comment();
drop trigger if exists after_comment on public.comments;
create trigger after_comment after insert on public.comments for each row execute function private.on_comment();

-- Comments and official replies of one post, oldest first
create or replace function public.post_comments(p_id uuid)
returns table (id text, author text, body text, is_official boolean, is_mine boolean, created_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select m.id::text, p.username, m.body, false, coalesce(m.user_id = auth.uid(), false), m.created_at
  from public.comments m join public.profiles p on p.id = m.user_id join public.complaints c on c.id = m.complaint_id
  where c.id = p_id and c.review_status = 'approved'
  union all
  select r.id::text, d.short_name, r.body, true, false, r.created_at
  from public.department_replies r join public.complaints c on c.id = r.complaint_id join public.departments d on d.id = c.department_id
  where c.id = p_id and c.review_status = 'approved'
  order by 6
$$;

-- ---------- 4. The feed -----------------------------------------------
drop function if exists public.public_feed(int, int, int);
create or replace function public.posts(p_sort text default 'new', p_search text default null, p_username text default null,
  p_city int default null, p_category int default null, p_department int default null, p_id uuid default null)
returns table (id uuid, code text, username text, title text, body text, photo text, category text, icon text,
  department_id int, department text, city text, area text, filed_at date, response_days int, responded_on date,
  department_status text, citizen_status text, supporters bigint, comments bigint, i_support boolean, is_mine boolean, created_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select * from (
    select c.id, c.code, p.username, c.title, c.description as body,
      case when c.show_photo then (select f.path from public.complaint_proofs f where f.complaint_id = c.id and f.kind = 'proof' and f.created_at <= c.reviewed_at
        and f.path !~* '\.(mp4|mov)$' order by f.created_at limit 1) end as photo,
      k.name as category, k.icon, d.id as department_id, d.short_name as department, t.name as city, c.area, c.filed_at, c.response_days, c.responded_on,
      c.department_status, c.citizen_status,
      (select count(*) from public.supports s where s.complaint_id = c.id) as supporters,
      (select count(*) from public.comments m where m.complaint_id = c.id)
        + (select count(*) from public.department_replies r where r.complaint_id = c.id) as comments,
      exists (select 1 from public.supports s where s.complaint_id = c.id and s.user_id = auth.uid()) as i_support,
      coalesce(c.user_id = auth.uid(), false) as is_mine, c.created_at
    from public.complaints c join public.profiles p on p.id = c.user_id join public.categories k on k.id = c.category_id
    join public.cities t on t.id = c.city_id join public.departments d on d.id = c.department_id
    where c.review_status = 'approved' and (p_id is null or c.id = p_id) and (p_city is null or c.city_id = p_city)
      and (p_category is null or c.category_id = p_category) and (p_department is null or c.department_id = p_department)
      and (p_username is null or p.username = lower(p_username)) and (p_sort <> 'open' or c.citizen_status <> 'resolved')
      and (coalesce(trim(p_search), '') = '' or strpos(lower(concat_ws(' ', c.title, c.description, p.username, d.name, d.short_name, k.name, t.name, c.area)), lower(trim(p_search))) > 0)
  ) x
  order by case when p_sort = 'top' then x.supporters * 2 + x.comments end desc nulls last, x.created_at desc
  limit 100
$$;

create or replace function public.top_trends()
returns table (department_id int, label text, posts bigint, open bigint)
language sql stable security definer set search_path = '' as $$
  select d.id, d.short_name, count(*), count(*) filter (where c.citizen_status <> 'resolved')
  from public.complaints c join public.departments d on d.id = c.department_id
  where c.review_status = 'approved' and c.created_at > now() - interval '14 days'
  group by d.id, d.short_name order by 3 desc, 4 desc, 2 limit 8
$$;

-- ---------- 5. More companies, universities, "add a new one" -----------
alter table public.departments add column if not exists suggested boolean not null default false;
insert into public.categories(name, icon) values ('University','university'),('Online shopping','shopping'),('Food and rides','delivery'),('Courier','delivery')
  on conflict (name) do nothing;
insert into public.portals(name, kind, description, url, helpline, is_escalation) values
('HEC Online Help','portal','Higher Education Commission. For complaints about universities.','https://onlinehelp.hec.gov.pk','051-111-119-432',true),
('Consumer Court','offline','Consumer court or council of your district. Rules differ by province.',null,null,true)
  on conflict (name) do nothing;
insert into public.departments(name, short_name, sector, description, escalate_to)
select v.name, v.short, v.sector, v.descr, (select id from public.portals where name = case v.sector when 'University' then 'HEC Online Help' else 'Consumer Court' end)
from (values
('Air University','Air University','University','Public university, Islamabad.'),
('National University of Sciences and Technology','NUST','University','Public university, Islamabad.'),
('COMSATS University Islamabad','COMSATS','University','Public university with several campuses.'),
('Quaid-i-Azam University','QAU','University','Public university, Islamabad.'),
('National University of Computer and Emerging Sciences','FAST-NUCES','University','Private university with several campuses.'),
('National University of Modern Languages','NUML','University','Public university with several campuses.'),
('International Islamic University Islamabad','IIUI','University','Public university, Islamabad.'),
('Bahria University','Bahria University','University','Public university with several campuses.'),
('Allama Iqbal Open University','AIOU','University','Public distance learning university.'),
('Virtual University of Pakistan','Virtual University','University','Public online university.'),
('University of the Punjab','Punjab University','University','Public university, Lahore.'),
('University of Engineering and Technology Lahore','UET Lahore','University','Public university, Lahore.'),
('Lahore University of Management Sciences','LUMS','University','Private university, Lahore.'),
('University of Karachi','Karachi University','University','Public university, Karachi.'),
('NED University of Engineering and Technology','NED University','University','Public university, Karachi.'),
('University of Peshawar','Peshawar University','University','Public university, Peshawar.'),
('Daraz','Daraz','Online shopping','Online marketplace.'),
('Foodpanda','Foodpanda','Food and rides','Food delivery.'),
('Careem','Careem','Food and rides','Ride hailing.'),
('inDrive','inDrive','Food and rides','Ride hailing.'),
('Yango','Yango','Food and rides','Ride hailing.'),
('Bykea','Bykea','Food and rides','Bike rides and delivery.'),
('TCS','TCS','Courier','Courier service.'),
('Leopards Courier','Leopards','Courier','Courier service.'),
('M and P Courier','M and P','Courier','Courier service.'),
('PostEx','PostEx','Courier','Courier service.')
) v(name, short, sector, descr) on conflict (name) do nothing;
insert into public.departments(name, short_name, sector, description, escalate_to)
select v.name, v.name, 'Telecom', 'Internet or payment service.', (select id from public.portals where name = 'PTA')
from (values ('Nayatel'),('StormFiber'),('Transworld Home')) v(name) on conflict (name) do nothing;

create or replace function public.add_company(p_name text, p_sector text) returns int
language plpgsql security definer set search_path = '' as $$
declare n text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g'); r int;
begin
  if private.my_role() is null then raise exception 'Please sign in.'; end if;
  if length(n) not between 2 and 60 then raise exception 'Write the full name of the company.'; end if;
  if length(trim(coalesce(p_sector, ''))) not between 2 and 40 then raise exception 'Choose what kind of company it is.'; end if;
  select id into r from public.departments where lower(name) = lower(n) or lower(short_name) = lower(n) limit 1;
  if r is not null then return r; end if;
  if (select count(*) from public.audit_log where actor_id = auth.uid() and action = 'insert departments' and created_at > now() - interval '1 day') >= 3
    then raise exception 'You can add 3 new companies in a day.'; end if;
  insert into public.departments(name, short_name, sector, active, suggested, escalate_to)
  values (n, left(n, 30), trim(p_sector), false, true,
    (select id from public.portals where name = case when p_sector = 'University' then 'HEC Online Help' else 'Consumer Court' end))
  returning id into r;
  return r;
end $$;

-- A new company appears in the list for everyone after its first complaint is approved
create or replace function private.on_approved() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.departments set active = true, suggested = false where id = new.department_id and suggested;
  return null;
end $$;
drop trigger if exists after_approved on public.complaints;
create trigger after_approved after update of review_status on public.complaints
  for each row when (new.review_status = 'approved') execute function private.on_approved();

-- ---------- 6. Admin: data by username or company -----------------------
create or replace function public.admin_groups(p_by text)
returns table (id text, label text, note text, total bigint, waiting bigint, not_solved bigint, solved bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.need_staff();
  return query
  select case when p_by = 'user' then p.id::text else d.id::text end,
    case when p_by = 'user' then '@' || p.username else d.short_name end,
    case when p_by = 'user' then p.email else d.sector end,
    count(*), count(*) filter (where c.review_status in ('pending','more_info')),
    count(*) filter (where c.review_status = 'approved' and c.citizen_status <> 'resolved'),
    count(*) filter (where c.review_status = 'approved' and c.citizen_status = 'resolved')
  from public.complaints c join public.profiles p on p.id = c.user_id join public.departments d on d.id = c.department_id
  group by 1, 2, 3 order by 4 desc, 2;
end $$;

-- ---------- 7. Permissions ---------------------------------------------
revoke execute on function public.username_free(text), public.update_my_profile(text,text,int,boolean,boolean), public.post_comments(uuid),
  public.posts(text,text,text,int,int,int,uuid), public.top_trends(), public.add_company(text,text), public.admin_groups(text) from public, anon, authenticated;
grant execute on function public.username_free(text), public.post_comments(uuid), public.posts(text,text,text,int,int,int,uuid), public.top_trends() to anon, authenticated;
grant execute on function public.update_my_profile(text,text,int,boolean,boolean), public.add_company(text,text), public.admin_groups(text) to authenticated;
revoke execute on all functions in schema private from public;
grant execute on function private.can_comment(uuid) to authenticated;

-- ---------- 8. DEMO POSTS (sample text, marked "Demo" in the app) -------
delete from auth.users where email like 'demo_@example.com';
delete from public.departments where name in ('Sample University', 'Sample Online Store') and not exists
  (select 1 from public.complaints c where c.department_id = departments.id);
insert into public.departments(name, short_name, sector, description, active, escalate_to)
select v.n, v.n, v.s, 'Invented name, used only in demo posts.', false, (select id from public.portals where name = v.p)
from (values ('Sample University','University','HEC Online Help'),('Sample Online Store','Online shopping','Consumer Court')) v(n, s, p) on conflict (name) do nothing;

insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at,
  raw_app_meta_data, raw_user_meta_data, confirmation_token, recovery_token, email_change_token_new, email_change)
select '00000000-0000-0000-0000-000000000000', ('de300000-0000-4000-8000-00000000000' || g)::uuid, 'authenticated', 'authenticated',
  'demo' || g || '@example.com', '', now(), now(), now(), '{"provider":"email","providers":["email"]}',
  jsonb_build_object('full_name', 'Demo Citizen ' || g, 'username', (array['ayesha_lhr','bilal_isb','hamza_pindi','sana.khi','usman99','zainab.k','ali_raza7','mahnoor_'])[g]), '', '', '', ''
from generate_series(1, 8) g;

alter table public.complaints disable trigger user;
alter table public.comments disable trigger user;

with p(n, u, short, cat, city, area, lat, lng, days, st, reply, cz, photo, title, body) as (values
(1,1,'LESCO','Electricity','Lahore','Johar Town',31.47,74.27,34,'awaiting',null,'unconfirmed','demo/demo_bill.jpg','Bill came 4 times higher than last month','My usage did not change but the bill is four times higher. I asked for a meter check and filed a complaint. Nobody has visited yet. Has anyone else in Johar Town got a bill like this?'),
(2,2,'CDA','Streetlights','Islamabad','G-11',33.67,72.99,21,'awaiting',null,'unconfirmed',null,'Whole street is dark after 7 pm','All the streetlights in our street have been off for three weeks. Children cannot walk back from tuition safely.'),
(3,4,'NADRA','Documents and ID','Karachi','Clifton',24.81,67.03,41,'under_process',null,'unconfirmed','demo/demo_status.jpg','CNIC renewal still "In process"','I paid for renewal six weeks ago. The status has not changed since the first day and the helpline tells me to wait.'),
(4,3,'IESCO','Electricity','Rawalpindi','Satellite Town',33.64,73.07,18,'closed',9,'not_resolved','demo/demo_sms.jpg','Complaint closed but transformer is still broken','I got an SMS that my complaint is resolved. The transformer is still broken and we still have no power in the evening.'),
(5,5,'Sample University','University','Islamabad','H-11',33.65,73.00,26,'awaiting',null,'unconfirmed',null,'Transcript not issued after 26 days','I need my transcript for a scholarship deadline. The office says the file is with another section.'),
(6,6,'SNGPL','Gas','Lahore','Model Town',31.48,74.32,12,'responded',4,'partial',null,'Gas pressure is better but only at night','A team came after four days. Pressure is fine at night, but there is still nothing when we cook in the morning.'),
(7,7,'Sample Online Store','Online shopping','Lahore','Gulberg',31.52,74.35,15,'awaiting',null,'unconfirmed',null,'Refund not received for a returned order','I returned a damaged item two weeks ago. The app says the refund is on its way, but nothing has reached my account.'),
(8,8,'CDA','Sanitation and garbage','Islamabad','I-10',33.65,73.04,9,'closed',3,'resolved',null,'Garbage finally collected','The garbage near our park was collected three days after my complaint. Thank you to the team.'),
(9,1,'LESCO','Electricity','Lahore','Gulberg',31.52,74.35,39,'closed',12,'not_resolved',null,'Voltage still drops every evening','They marked it closed after a phone call. The voltage still drops at 7 pm and our fridge has stopped working.'),
(10,3,'IESCO','Electricity','Islamabad','G-9',33.69,73.03,7,'responded',2,'resolved',null,'Loose wire repaired in two days','A wire was hanging over the pavement. They replied quickly and fixed it in two days.')
), filler as (
  select 10 + (row_number() over (order by g, t.short, t.area))::int n, t.*, g from (values
    ('LESCO','Electricity','Lahore','Johar Town',31.47,74.27,'Power cuts longer than the schedule'),('LESCO','Electricity','Lahore','Gulberg',31.52,74.35,'New meter not installed'),
    ('IESCO','Electricity','Islamabad','G-9',33.69,73.03,'Low voltage every evening'),('IESCO','Electricity','Rawalpindi','Satellite Town',33.64,73.07,'Wrong meter reading'),
    ('SNGPL','Gas','Rawalpindi','Saddar',33.60,73.05,'Very low gas pressure'),('SNGPL','Gas','Lahore','Model Town',31.48,74.32,'New gas connection delayed'),
    ('NADRA','Documents and ID','Karachi','Clifton',24.81,67.03,'Card not delivered'),('NADRA','Documents and ID','Islamabad','F-8',33.71,73.04,'Name correction pending'),
    ('CDA','Sanitation and garbage','Islamabad','I-10',33.65,73.04,'Garbage not collected'),('CDA','Streetlights','Islamabad','G-11',33.67,72.99,'Streetlights not working')
  ) t(short, cat, city, area, lat, lng, title) cross join generate_series(1, 5) g
), everything as (
  select n, u, short, cat, city, area, lat, lng, private.today() - days filed, st, case when reply is null then null else private.today() - days + reply end replied, cz,
    photo, title, body, now() - make_interval(hours => n * 3 - 2) made from p
  union all
  select n, 1 + n % 8, short, cat, city, area, lat, lng, private.today() - (20 + n * 17 % 150), s.st,
    case when s.st in ('responded','closed') then private.today() - (20 + n * 17 % 150) + 3 + n % 14 end,
    case when s.st in ('responded','closed') then (array['resolved','not_resolved','resolved','partial','not_resolved','resolved','unconfirmed'])[1 + n % 7] else 'unconfirmed' end,
    null, title, 'This problem in ' || area || ' has been going on for some time. I filed a complaint and I am tracking it here.', now() - make_interval(hours => 30 + (n * 7) % 290)
  from filler cross join lateral (select (array['closed','responded','closed','awaiting','under_process','closed','responded','awaiting'])[1 + n * 3 % 8] st) s
)
insert into public.complaints (code, user_id, title, description, portal_id, department_id, category_id, city_id, area, lat, lng, ticket_no, filed_at,
  response_days, review_status, reviewed_at, department_status, responded_on, citizen_status, reopened_count, show_photo, created_at)
select 'DEMO-' || lpad(e.n::text, 5, '0'), ('de300000-0000-4000-8000-00000000000' || e.u)::uuid, e.title, e.body,
  (select id from public.portals where name = 'Pakistan Citizen''s Portal'), d.id, (select id from public.categories where name = e.cat),
  (select id from public.cities where name = e.city), e.area, e.lat, e.lng, 'DEMO' || e.n, e.filed, d.response_days, 'approved', now(), e.st, e.replied, e.cz,
  case when e.st = 'closed' and e.cz = 'not_resolved' then 1 else 0 end, e.photo is not null, e.made
from everything e join public.departments d on d.short_name = e.short;

insert into public.complaint_proofs (complaint_id, uploaded_by, kind, path, sha256)
select c.id, c.user_id, 'proof', v.path, v.path from (values ('DEMO-00001','demo/demo_bill.jpg'),('DEMO-00003','demo/demo_status.jpg'),('DEMO-00004','demo/demo_sms.jpg')) v(code, path)
join public.complaints c on c.code = v.code;

insert into public.supports (complaint_id, user_id)
select c.id, p.id from public.complaints c cross join public.profiles p
where c.code like 'DEMO-%' and p.email like 'demo_@example.com' and p.id <> c.user_id
  and right(p.id::text, 1)::int <= case when right(c.code, 5)::int <= 4 then 9 - right(c.code, 5)::int else (right(c.code, 5)::int * 5) % 5 + right(c.code, 5)::int % 4 end;

insert into public.comments (complaint_id, user_id, body, created_at)
select c.id, ('de300000-0000-4000-8000-00000000000' || v.u)::uuid, v.body, c.created_at + make_interval(mins => v.m)
from (values
('DEMO-00001',3,12,'Same here. Mine doubled this month.'),('DEMO-00001',6,25,'Ask for a meter check in writing and keep the receipt.'),('DEMO-00001',7,41,'I filed one too. Tracking it here.'),
('DEMO-00002',8,20,'Our street in G-11 is also dark.'),('DEMO-00002',5,33,'Please report it, more complaints help.'),
('DEMO-00003',2,15,'Mine took five weeks. Keep your token number safe.'),('DEMO-00004',1,18,'They closed mine the same way.'),('DEMO-00004',5,40,'Mark it not solved and escalate to NEPRA.'),
('DEMO-00005',4,22,'You can also write to HEC Online Help.'),('DEMO-00007',2,30,'Did they give you a return number?'),('DEMO-00008',6,14,'Good to see one solved!')
) v(code, u, m, body) join public.complaints c on c.code = v.code where c.created_at + make_interval(mins => v.m) < now();

alter table public.complaints enable trigger user;
alter table public.comments enable trigger user;

select count(*) as demo_posts from public.complaints where code like 'DEMO-%';
