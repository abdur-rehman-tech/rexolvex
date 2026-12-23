-- =====================================================================
--  RexolveX : final update. Run after social_update.txt
--  SQL Editor > new query > paste all > Run. Safe to run again.
-- =====================================================================

-- ---------- 1. Posts go live at once, but only with a picture ----------
alter table public.complaints drop constraint if exists complaints_review_status_check;
alter table public.complaints add constraint complaints_review_status_check
  check (review_status in ('pending','approved','rejected','more_info','hidden'));

create or replace function private.after_new_complaint() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.event(new.id, 'filed', 'Complaint filed on ' ||
    (select name from public.portals where id = new.portal_id) || ' on ' || to_char(new.filed_at, 'DD Mon YYYY') || '.', 'citizen');
  return null;
end $$;

create or replace function private.on_proof_added() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c public.complaints;
begin
  if new.kind = 'proof' and new.path !~* '\.(mp4|mov)$' then
    update public.complaints set review_status = 'approved', reviewed_at = now()
      where id = new.complaint_id and review_status = 'pending' and reviewed_at is null returning * into c;
    if c.id is not null then
      perform private.event(c.id, 'posted', 'Posted on RexolveX with a picture as proof.', 'citizen');
      perform private.notify(c.user_id, c.id, 'Your post is live', c.code || ' is now in the feed. Tell us when you get a reply.');
    end if;
  end if;
  return null;
end $$;
drop trigger if exists after_proof on public.complaint_proofs;
create trigger after_proof after insert on public.complaint_proofs for each row execute function private.on_proof_added();
revoke execute on function public.review_complaint(uuid,text,text,boolean), public.resubmit_complaint(uuid,text,text) from authenticated;

-- ---------- 2. Five different reports hide a post, blocked users cannot act
create or replace function private.on_flag() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c public.complaints;
begin
  if (select count(distinct reporter_id) from public.flags where complaint_id = new.complaint_id and status = 'open') >= 5 then
    update public.complaints set review_status = 'hidden' where id = new.complaint_id and review_status = 'approved' returning * into c;
    if c.id is not null then
      perform private.event(c.id, 'hidden', 'Hidden after several reports. The RexolveX team is checking it.', 'rexolvex');
      perform private.notify(c.user_id, c.id, 'Your post is hidden', c.code || ' was reported by several people. Our team is checking it.');
    end if;
  end if;
  return null;
end $$;
drop trigger if exists after_flag on public.flags;
create trigger after_flag after insert on public.flags for each row execute function private.on_flag();
drop policy if exists "add flags" on public.flags;
create policy "add flags" on public.flags for insert to authenticated
  with check (reporter_id = auth.uid() and status = 'open' and private.my_role() is not null and not private.owns(complaint_id));
drop policy if exists "add support" on public.supports;
create policy "add support" on public.supports for insert to authenticated
  with check (user_id = auth.uid() and private.my_role() is not null and private.can_comment(complaint_id));

drop function if exists public.close_flag(uuid, boolean, text);
create or replace function public.moderate(p_id uuid, p_action text, p_note text default '')
returns void language plpgsql security definer set search_path = '' as $$
declare c public.complaints;
begin
  perform private.need_staff();
  select * into c from public.complaints where id = p_id for update;
  if c.id is null then raise exception 'Post not found.'; end if;
  if p_action not in ('keep','remove','block') then raise exception 'Unknown action.'; end if;
  if p_action = 'keep' then
    if c.review_status in ('hidden','rejected') then
      update public.complaints set review_status = 'approved', review_note = null where id = p_id;
      perform private.notify(c.user_id, p_id, 'Your post is back', c.code || ' was checked and is public again.');
    end if;
  else
    if length(trim(coalesce(p_note,''))) < 5 then raise exception 'Please write a reason for the user.'; end if;
    update public.complaints set review_status = 'rejected', review_note = trim(p_note) where id = p_id;
    perform private.event(p_id, 'removed', 'Removed by RexolveX: ' || trim(p_note), 'rexolvex');
    perform private.notify(c.user_id, p_id, 'Your post was removed', c.code || ': ' || trim(p_note));
    if p_action = 'block' then
      if (select role from public.profiles where id = c.user_id) <> 'citizen' then raise exception 'Only a citizen account can be blocked here.'; end if;
      update public.profiles set suspended = true, trust_score = 0 where id = c.user_id;
    end if;
  end if;
  update public.flags set status = case when p_action = 'keep' then 'dismissed' else 'actioned' end where complaint_id = p_id and status = 'open';
  perform private.log('post ' || p_action, c.code || ' by @' || (select username from public.profiles where id = c.user_id));
end $$;

-- ---------- 3. Company notices : "why are these not solved?" ------------
alter table public.departments add column if not exists contact_email text;
create table if not exists public.company_notices (
  id bigserial primary key,
  department_id int not null references public.departments(id) on delete cascade,
  sent_by uuid references public.profiles(id) on delete set null,
  open_posts int not null,
  message text not null,
  sent_at timestamptz not null default now(),
  reply text,
  replied_at timestamptz
);
create index if not exists company_notices_department on public.company_notices (department_id, sent_at desc);
alter table public.company_notices enable row level security;
revoke all on public.company_notices from anon, authenticated;

create or replace function public.notices_of(p_department int default null)
returns table (id bigint, department_id int, company text, open_posts int, message text, sent_at timestamptz, reply text, replied_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select n.id, n.department_id, d.short_name, n.open_posts, n.message, n.sent_at, n.reply, n.replied_at
  from public.company_notices n join public.departments d on d.id = n.department_id
  where p_department is null or n.department_id = p_department order by n.sent_at desc limit 50
$$;

create or replace function public.send_notice(p_department int, p_message text)
returns void language plpgsql security definer set search_path = '' as $$
declare n int; d text;
begin
  perform private.need_staff();
  select short_name into d from public.departments where id = p_department;
  select count(*) into n from public.complaints where department_id = p_department and review_status = 'approved' and citizen_status <> 'resolved'
    and code not like 'RS-%';
  if n = 0 then raise exception 'This company has no real open posts.'; end if;
  if length(trim(coalesce(p_message,''))) < 30 then raise exception 'The message is too short.'; end if;
  if exists (select 1 from public.company_notices where department_id = p_department and sent_at > now() - interval '3 days') then
    raise exception 'This company was asked in the last 3 days. Give it time to reply.'; end if;
  insert into public.company_notices(department_id, sent_by, open_posts, message) values (p_department, auth.uid(), n, left(trim(p_message), 4000));
  insert into public.notifications(user_id, complaint_id, title, body)
    select c.user_id, c.id, 'We asked ' || d, 'RexolveX asked ' || d || ' why ' || c.code || ' is not solved.'
    from public.complaints c join public.profiles p on p.id = c.user_id
    where c.department_id = p_department and c.review_status = 'approved' and c.citizen_status <> 'resolved' and p.notify_status;
  perform private.log('company notice', d || ', ' || n || ' open posts');
end $$;

create or replace function public.answer_notice(p_id bigint, p_reply text)
returns void language plpgsql security definer set search_path = '' as $$
declare n public.company_notices; d text;
begin
  select * into n from public.company_notices where id = p_id for update;
  if n.id is null then raise exception 'Notice not found.'; end if;
  if not (private.is_staff() or coalesce(private.my_department() = n.department_id, false)) then raise exception 'You cannot answer this notice.'; end if;
  if length(trim(coalesce(p_reply,''))) < 5 then raise exception 'Write the reply first.'; end if;
  update public.company_notices set reply = left(trim(p_reply), 3000), replied_at = now() where id = p_id;
  select short_name into d from public.departments where id = n.department_id;
  insert into public.notifications(user_id, complaint_id, title, body)
    select c.user_id, c.id, d || ' answered', d || ' replied to RexolveX. Read it on the company page.'
    from public.complaints c join public.profiles p on p.id = c.user_id
    where c.department_id = n.department_id and c.review_status = 'approved' and c.citizen_status <> 'resolved' and p.notify_status;
  perform private.log('notice answered', d);
end $$;

-- Most unsolved posts in the last 30 days
create or replace function public.red_list()
returns table (department_id int, company text, sector text, open bigint, total bigint, asked_at timestamptz, answered boolean)
language sql stable security definer set search_path = '' as $$
  select d.id, d.short_name, d.sector, count(*) filter (where c.citizen_status <> 'resolved'), count(*), n.sent_at, n.replied_at is not null
  from public.complaints c join public.departments d on d.id = c.department_id
  left join lateral (select sent_at, replied_at from public.company_notices x where x.department_id = d.id order by x.sent_at desc limit 1) n on true
  where c.review_status = 'approved' and c.created_at > now() - interval '30 days'
  group by d.id, d.short_name, d.sector, n.sent_at, n.replied_at
  having count(*) filter (where c.citizen_status <> 'resolved') > 0
  order by 4 desc, 5 desc, 2 limit 10
$$;

-- ---------- 4. Feed also tells if the company was asked ----------------
drop function if exists public.posts(text,text,text,int,int,int,uuid);
create function public.posts(p_sort text default 'new', p_search text default null, p_username text default null,
  p_city int default null, p_category int default null, p_department int default null, p_id uuid default null)
returns table (id uuid, code text, username text, title text, body text, photo text, category text, icon text,
  department_id int, department text, city text, area text, filed_at date, response_days int, responded_on date,
  department_status text, citizen_status text, likes bigint, comments bigint, i_like boolean, is_mine boolean, created_at timestamptz,
  asked_at timestamptz, answered_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select * from (
    select c.id, c.code, p.username, c.title, c.description as body,
      case when c.show_photo then (select f.path from public.complaint_proofs f where f.complaint_id = c.id and f.kind = 'proof' and f.created_at <= c.reviewed_at
        and f.path !~* '\.(mp4|mov)$' order by f.created_at limit 1) end as photo,
      k.name as category, k.icon, d.id as department_id, d.short_name as department, t.name as city, c.area, c.filed_at, c.response_days, c.responded_on,
      c.department_status, c.citizen_status,
      (select count(*) from public.supports s where s.complaint_id = c.id) as likes,
      (select count(*) from public.comments m where m.complaint_id = c.id)
        + (select count(*) from public.department_replies r where r.complaint_id = c.id) as comments,
      exists (select 1 from public.supports s where s.complaint_id = c.id and s.user_id = auth.uid()) as i_like,
      coalesce(c.user_id = auth.uid(), false) as is_mine, c.created_at, n.sent_at as asked_at, n.replied_at as answered_at
    from public.complaints c join public.profiles p on p.id = c.user_id join public.categories k on k.id = c.category_id
    join public.cities t on t.id = c.city_id join public.departments d on d.id = c.department_id
    left join lateral (select x.sent_at, x.replied_at from public.company_notices x
      where x.department_id = d.id and x.sent_at > c.created_at and c.citizen_status <> 'resolved' order by x.sent_at desc limit 1) n on true
    where c.review_status = 'approved' and (p_id is null or c.id = p_id) and (p_city is null or c.city_id = p_city)
      and (p_category is null or c.category_id = p_category) and (p_department is null or c.department_id = p_department)
      and (p_username is null or p.username = lower(p_username)) and (p_sort <> 'open' or c.citizen_status <> 'resolved')
      and (coalesce(trim(p_search), '') = '' or strpos(lower(concat_ws(' ', c.title, c.description, p.username, d.name, d.short_name, k.name, t.name, c.area)), lower(trim(p_search))) > 0)
  ) x
  order by case when p_sort = 'top' then x.likes * 2 + x.comments end desc nulls last, x.created_at desc
  limit 100
$$;

-- ---------- 5. FBR and its ombudsman ------------------------------------
insert into public.categories(name, icon) values ('Tax','tax') on conflict (name) do nothing;
insert into public.portals(name, kind, description, url, is_escalation) values
('Federal Tax Ombudsman','portal','For complaints against FBR and tax offices.','https://www.fto.gov.pk',true) on conflict (name) do nothing;
insert into public.departments(name, short_name, sector, description, website, escalate_to)
values ('Federal Board of Revenue','FBR','Tax','Federal taxes, returns and refunds.','https://www.fbr.gov.pk',(select id from public.portals where name = 'Federal Tax Ombudsman'))
on conflict (name) do nothing;

-- ---------- 6. Permissions ----------------------------------------------
revoke execute on function public.moderate(uuid,text,text), public.notices_of(int), public.send_notice(int,text), public.answer_notice(bigint,text),
  public.red_list(), public.posts(text,text,text,int,int,int,uuid) from public, anon, authenticated;
grant execute on function public.notices_of(int), public.red_list(), public.posts(text,text,text,int,int,int,uuid) to anon, authenticated;
grant execute on function public.moderate(uuid,text,text), public.send_notice(int,text), public.answer_notice(bigint,text) to authenticated;
revoke execute on all functions in schema private from public;

-- ---------- 7. Eleven sample posts (codes start with RS-) ---------------
delete from auth.users where email like 'demo_@example.com';
delete from public.company_notices where message like 'Sample notice.%';
delete from public.departments where name in ('Sample University','Sample Online Store','Northgate University','Northgate Online Store')
  and not exists (select 1 from public.complaints c where c.department_id = departments.id);
insert into public.departments(name, short_name, sector, description, active, escalate_to)
select v.n, v.n, v.s, 'Invented name, used only in sample posts.', false, (select id from public.portals where name = v.p)
from (values ('Northgate University','University','HEC Online Help'),('Northgate Online Store','Online shopping','Consumer Court')) v(n, s, p) on conflict (name) do nothing;

insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at,
  raw_app_meta_data, raw_user_meta_data, confirmation_token, recovery_token, email_change_token_new, email_change)
select '00000000-0000-0000-0000-000000000000', ('de300000-0000-4000-8000-00000000000' || g)::uuid, 'authenticated', 'authenticated',
  'demo' || g || '@example.com', '', now(), now(), now(), '{"provider":"email","providers":["email"]}',
  jsonb_build_object('full_name', 'Sample Citizen ' || g, 'username', (array['ayesha_lhr','bilal_isb','hamza_pindi','sana.khi','usman99','zainab.k','ali_raza7','mahnoor_'])[g]), '', '', '', ''
from generate_series(1, 8) g;

alter table public.complaints disable trigger user;
alter table public.complaint_proofs disable trigger user;
alter table public.comments disable trigger user;

with p(n, u, dept, cat, city, area, lat, lng, days, hrs, st, reply, cz, photo, title, body) as (values
(1,1,'LESCO','Electricity','Lahore','Johar Town',31.47,74.27,34,2,'awaiting',null,'unconfirmed','p_bill','Bill came 4 times higher than last month','My usage did not change but the bill is four times higher. I asked for a meter check and filed a complaint. Nobody has visited yet.'),
(2,4,'NADRA','Documents and ID','Karachi','Clifton',24.81,67.03,41,5,'under_process',null,'unconfirmed','p_nadra','CNIC renewal still in process after 41 days','I paid for renewal six weeks ago. The status has not changed since the first day and the helpline only tells me to wait.'),
(3,5,'FBR','Tax','Islamabad','Blue Area',33.71,73.06,63,8,'awaiting',null,'unconfirmed','p_fbr','Tax refund pending for two months','My refund claim was accepted two months ago. The amount has not reached my bank account and my emails get no answer.'),
(4,2,'WASA Rawalpindi','Water supply','Rawalpindi','Satellite Town',33.64,73.07,16,11,'awaiting',null,'unconfirmed','p_water','No water in our street for 16 days','We buy a tanker every third day. The complaint office says the motor will be repaired soon, but nobody gives a date.'),
(5,8,'Northgate University','University','Islamabad','H-11',33.65,73.00,26,170,'awaiting',null,'unconfirmed','p_uni','Transcript not issued after 26 days','I need my transcript for a scholarship deadline. The office says the file is with another section.'),
(6,6,'SNGPL','Gas','Lahore','Model Town',31.48,74.32,12,30,'responded',4,'partial','p_gas','Gas pressure is better but only at night','A team came after four days. Pressure is fine at night, but there is nothing when we cook in the morning.'),
(7,3,'IESCO','Electricity','Rawalpindi','Saddar',33.60,73.05,18,150,'closed',9,'not_resolved','p_sms','Complaint closed but the transformer is still broken','I got a message that my complaint is resolved. The transformer is still broken and we have no power in the evening.'),
(8,8,'CDA','Sanitation and garbage','Islamabad','I-10',33.65,73.04,9,40,'closed',3,'resolved','p_garbage','Garbage finally collected','The garbage near our park was collected three days after my complaint. Thank you to the team.'),
(9,7,'PTCL','Telecom and internet','Lahore','Gulberg',31.52,74.35,11,22,'under_process',null,'unconfirmed','p_net','Internet has been down for 11 days','The red light is on since last week. I work from home and use mobile data every day. They say a technician will come.'),
(10,1,'Municipal office','Roads','Lahore','Township',31.45,74.31,52,55,'responded',20,'not_resolved','p_road','Deep holes in the road near the school','They filled two holes and left. After the rain the road is worse and motorbikes slip here every week.'),
(11,5,'Northgate Online Store','Online shopping','Karachi','Gulshan',24.92,67.09,15,190,'awaiting',null,'unconfirmed','p_store','Refund not received for a returned order','I returned a damaged item two weeks ago. The app says the refund is on its way, but nothing has reached my account.')
), ins as (
  insert into public.complaints (code, user_id, title, description, portal_id, department_id, category_id, city_id, area, lat, lng, ticket_no, filed_at,
    response_days, review_status, reviewed_at, department_status, responded_on, citizen_status, reopened_count, show_photo, created_at)
  select 'RS-' || lpad(p.n::text, 5, '0'), ('de300000-0000-4000-8000-00000000000' || p.u)::uuid, p.title, p.body,
    (select id from public.portals where name = 'Department app or website'), d.id, (select id from public.categories where name = p.cat),
    (select id from public.cities where name = p.city), p.area, p.lat, p.lng, 'RS' || p.n, private.today() - p.days, d.response_days, 'approved', now(), p.st,
    private.today() - p.days + p.reply, p.cz, case when p.st = 'closed' and p.cz = 'not_resolved' then 1 else 0 end, true, now() - make_interval(hours => p.hrs)
  from p join public.departments d on d.short_name = p.dept returning id, user_id, code
)
insert into public.complaint_proofs (complaint_id, uploaded_by, kind, path, sha256)
select ins.id, ins.user_id, 'proof', 'demo/' || p.photo || '.jpg', p.photo from ins join p on ins.code = 'RS-' || lpad(p.n::text, 5, '0');

insert into public.supports (complaint_id, user_id)
select c.id, p.id from public.complaints c cross join public.profiles p
where c.code like 'RS-%' and p.email like 'demo_@example.com' and p.id <> c.user_id
  and right(p.id::text, 1)::int <= (array[8,7,4,8,6,3,7,5,4,6,2])[right(c.code, 5)::int];

insert into public.comments (complaint_id, user_id, body, created_at)
select c.id, ('de300000-0000-4000-8000-00000000000' || v.u)::uuid, v.body, c.created_at + make_interval(mins => v.m)
from (values
(1,3,30,'Same here. Mine doubled this month.'),(1,6,95,'Ask for a meter check in writing and keep the receipt.'),(2,2,40,'Mine took five weeks. Keep your token number safe.'),
(3,7,60,'You can write to the Federal Tax Ombudsman.'),(4,3,25,'Our street has no water either.'),(4,1,70,'How much do you pay for one tanker?'),
(5,4,35,'You can also write to HEC Online Help.'),(7,1,50,'They closed mine the same way.'),(7,5,120,'Mark it not solved and escalate to NEPRA.'),
(8,6,45,'Good to see one solved!'),(9,2,80,'Try calling 1218 in the morning.'),(10,7,90,'Please report it again, someone will get hurt.')
) v(n, u, m, body) join public.complaints c on c.code = 'RS-' || lpad(v.n::text, 5, '0');

insert into public.company_notices(department_id, open_posts, message, sent_at, reply, replied_at)
select d.id, 1, 'Sample notice. ' || d.short_name || ' was asked why posts about it are not solved.', now() - make_interval(days => v.ago), v.reply, case when v.reply is null then null else now() - interval '2 days' end
from (values ('Northgate Online Store',6,null),('Northgate University',5,'The records office was short of staff. Pending transcripts will be issued within one week.')) v(short, ago, reply) join public.departments d on d.short_name = v.short;

alter table public.complaints enable trigger user;
alter table public.complaint_proofs enable trigger user;
alter table public.comments enable trigger user;

select count(*) as sample_posts from public.complaints where code like 'RS-%';
