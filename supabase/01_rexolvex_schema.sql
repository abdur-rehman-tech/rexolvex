-- =====================================================================
--  REXOLVEX : complete Supabase schema
--  Supabase > SQL Editor > New query > paste ALL of this > Run (once)
-- =====================================================================

create schema if not exists private;
grant usage on schema private to anon, authenticated;

-- ---------- 1. TABLES -------------------------------------------------

create table public.cities (
  id serial primary key,
  name text not null unique,
  province text not null,
  lat double precision not null,
  lng double precision not null
);

create table public.categories (
  id serial primary key,
  name text not null unique,
  icon text not null default 'other',
  active boolean not null default true
);

create table public.portals (
  id serial primary key,
  name text not null unique,
  kind text not null default 'portal' check (kind in ('portal','offline')),
  description text not null default '',
  url text,
  helpline text,
  ticket_pattern text,          -- optional regex, only used to show a warning
  ticket_example text,
  is_escalation boolean not null default false,
  active boolean not null default true
);

create table public.departments (
  id serial primary key,
  name text not null unique,
  short_name text not null,
  sector text not null,
  description text not null default '',
  website text,
  helpline text,
  escalate_to int references public.portals(id) on delete set null,
  response_days int check (response_days between 1 and 365), -- null = no published deadline
  response_source text,         -- link that proves the deadline
  active boolean not null default true,
  constraint deadline_needs_source check (response_days is null or length(coalesce(response_source,'')) > 5)
);

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  email text not null default '',
  city_id int references public.cities(id) on delete set null,
  role text not null default 'citizen' check (role in ('citizen','moderator','admin','department')),
  department_id int references public.departments(id) on delete set null,
  trust_score int not null default 50 check (trust_score between 0 and 100),
  suspended boolean not null default false,
  notify_status boolean not null default true,
  notify_reminders boolean not null default true,
  created_at timestamptz not null default now()
);

create sequence public.complaint_code_seq;

create table public.complaints (
  id uuid primary key default gen_random_uuid(),
  code text not null unique default '',
  user_id uuid not null references public.profiles(id) on delete cascade,
  title text not null check (length(trim(title)) between 5 and 120),
  description text not null check (length(trim(description)) between 15 and 4000),
  portal_id int not null references public.portals(id),
  department_id int not null references public.departments(id),
  category_id int not null references public.categories(id),
  city_id int not null references public.cities(id),
  area text not null check (length(trim(area)) between 2 and 80),
  lat double precision,         -- rounded to about 1 km before saving
  lng double precision,
  ticket_no text,
  tracking_url text,
  filed_at date not null,
  response_days int,            -- copied from the department when added
  review_status text not null default 'pending'
    check (review_status in ('pending','approved','rejected','more_info')),
  review_note text,
  reviewed_at timestamptz,
  department_status text not null default 'awaiting'
    check (department_status in ('awaiting','under_process','responded','closed')),
  department_status_source text not null default 'citizen'
    check (department_status_source in ('citizen','official')),
  responded_on date,
  citizen_status text not null default 'unconfirmed'
    check (citizen_status in ('unconfirmed','resolved','partial','not_resolved')),
  was_contacted boolean,
  is_satisfied boolean,
  reopened_count int not null default 0,
  remind_on date,
  created_at timestamptz not null default now()
);
create index on public.complaints (user_id);
create index on public.complaints (department_id, review_status);
create index on public.complaints (city_id, category_id);
create unique index one_ticket_once on public.complaints (portal_id, lower(ticket_no))
  where ticket_no is not null and review_status <> 'rejected';

create table public.complaint_proofs (
  id uuid primary key default gen_random_uuid(),
  complaint_id uuid not null references public.complaints(id) on delete cascade,
  uploaded_by uuid references public.profiles(id) on delete set null,
  kind text not null default 'proof' check (kind in ('proof','followup','resolution')),
  path text not null unique,
  sha256 text not null,
  created_at timestamptz not null default now()
);
create index on public.complaint_proofs (complaint_id);
create index on public.complaint_proofs (sha256);

create table public.complaint_events (
  id bigserial primary key,
  complaint_id uuid not null references public.complaints(id) on delete cascade,
  kind text not null,
  message text not null,
  actor text not null check (actor in ('citizen','rexolvex','department')),
  created_at timestamptz not null default now()
);
create index on public.complaint_events (complaint_id);

create table public.department_replies (
  id uuid primary key default gen_random_uuid(),
  complaint_id uuid not null references public.complaints(id) on delete cascade,
  author_id uuid references public.profiles(id) on delete set null,
  body text not null check (length(trim(body)) between 5 and 3000),
  created_at timestamptz not null default now()
);
create index on public.department_replies (complaint_id);

create table public.escalations (
  id uuid primary key default gen_random_uuid(),
  complaint_id uuid not null references public.complaints(id) on delete cascade,
  portal_id int not null references public.portals(id),
  ticket_no text,
  filed_at date not null default current_date,
  created_at timestamptz not null default now()
);
create index on public.escalations (complaint_id);

create table public.supports (
  complaint_id uuid references public.complaints(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (complaint_id, user_id)
);

create table public.notifications (
  id bigserial primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  complaint_id uuid references public.complaints(id) on delete cascade,
  title text not null,
  body text not null,
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);
create index on public.notifications (user_id, created_at desc);

create table public.flags (
  id uuid primary key default gen_random_uuid(),
  complaint_id uuid not null references public.complaints(id) on delete cascade,
  reporter_id uuid references public.profiles(id) on delete set null,
  reason text not null check (length(trim(reason)) between 3 and 500),
  status text not null default 'open' check (status in ('open','actioned','dismissed')),
  created_at timestamptz not null default now(),
  unique (complaint_id, reporter_id)
);

create table public.audit_log (
  id bigserial primary key,
  actor_id uuid,
  actor_name text,
  action text not null,
  detail text not null default '',
  created_at timestamptz not null default now()
);

create table public.ai_usage (
  user_id uuid references public.profiles(id) on delete cascade,
  day date not null default current_date,
  used int not null default 0,
  primary key (user_id, day)
);

-- ---------- 2. PRIVATE HELPERS (not reachable from the API) ------------

create function private.today() returns date language sql stable as
$$ select (now() at time zone 'Asia/Karachi')::date $$;

create function private.my_role() returns text
language sql stable security definer set search_path = '' as
$$ select p.role from public.profiles p where p.id = auth.uid() and not p.suspended $$;

create function private.is_staff() returns boolean
language sql stable security definer set search_path = '' as
$$ select coalesce(private.my_role() in ('admin','moderator'), false) $$;

create function private.is_admin() returns boolean
language sql stable security definer set search_path = '' as
$$ select coalesce(private.my_role() = 'admin', false) $$;

create function private.my_department() returns int
language sql stable security definer set search_path = '' as
$$ select p.department_id from public.profiles p
   where p.id = auth.uid() and p.role = 'department' and not p.suspended $$;

create function private.owns(p_complaint uuid) returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.complaints c where c.id = p_complaint and c.user_id = auth.uid()) $$;

create function private.dept_can_see(p_complaint uuid) returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.complaints c
     where c.id = p_complaint and c.review_status = 'approved'
       and c.department_id = private.my_department()) $$;

create function private.can_read_file(p_path text) returns boolean
language sql stable security definer set search_path = '' as
$$ select private.is_staff()
     or split_part(p_path, '/', 1) = auth.uid()::text
     or exists (select 1 from public.complaint_proofs f
          join public.complaints c on c.id = f.complaint_id
          where f.path = p_path and f.kind = 'resolution' and c.user_id = auth.uid()) $$;

create function private.log(p_action text, p_detail text) returns void
language sql security definer set search_path = '' as
$$ insert into public.audit_log(actor_id, actor_name, action, detail)
   values (auth.uid(), (select full_name from public.profiles where id = auth.uid()), p_action, p_detail) $$;

create function private.event(p_id uuid, p_kind text, p_msg text, p_actor text) returns void
language sql security definer set search_path = '' as
$$ insert into public.complaint_events(complaint_id, kind, message, actor) values (p_id, p_kind, p_msg, p_actor) $$;

create function private.notify(p_user uuid, p_id uuid, p_title text, p_body text, p_reminder boolean default false)
returns void language sql security definer set search_path = '' as
$$ insert into public.notifications(user_id, complaint_id, title, body)
   select p.id, p_id, p_title, p_body from public.profiles p
   where p.id = p_user and case when p_reminder then p.notify_reminders else p.notify_status end $$;

create function private.need_staff() returns void language plpgsql set search_path = '' as
$$ begin if not private.is_staff() then raise exception 'Only RexolveX staff can do this.'; end if; end $$;

create function private.need_admin() returns void language plpgsql set search_path = '' as
$$ begin if not private.is_admin() then raise exception 'Only an admin can do this.'; end if; end $$;

create function private.my_complaint(p_id uuid) returns public.complaints
language plpgsql security definer set search_path = '' as $$
declare c public.complaints;
begin
  select * into c from public.complaints where id = p_id and user_id = auth.uid() for update;
  if c.id is null then raise exception 'Complaint not found.'; end if;
  return c;
end $$;

-- ---------- 3. TRIGGERS -----------------------------------------------

create function private.on_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles(id, full_name, email, city_id)
  values (new.id, left(coalesce(new.raw_user_meta_data->>'full_name', ''), 80), coalesce(new.email, ''),
          (select id from public.cities where id::text = new.raw_user_meta_data->>'city_id'));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function private.on_new_user();

-- Every value a citizen is not allowed to choose is set here.
create function private.on_new_complaint() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.profiles; k text;
begin
  select * into p from public.profiles where id = new.user_id;
  if p.suspended then raise exception 'Your account is suspended.'; end if;
  if new.filed_at > private.today() then raise exception 'The filing date cannot be in the future.'; end if;
  if new.filed_at < private.today() - 730 then raise exception 'Complaints older than two years cannot be added.'; end if;
  perform pg_advisory_xact_lock(hashtext(new.user_id::text));
  if (select count(*) from public.complaints
      where user_id = new.user_id and created_at > now() - interval '24 hours') >= 5 then
    raise exception 'Daily limit reached: you can add 5 complaints in 24 hours.';
  end if;
  new.ticket_no := nullif(upper(trim(coalesce(new.ticket_no, ''))), '');
  select kind into k from public.portals where id = new.portal_id;
  if k = 'portal' and new.ticket_no is null then raise exception 'A reference number is required for this portal.'; end if;
  if new.ticket_no is not null and exists (select 1 from public.complaints c
      where c.portal_id = new.portal_id and lower(c.ticket_no) = lower(new.ticket_no) and c.review_status <> 'rejected') then
    raise exception 'This reference number is already on RexolveX.';
  end if;
  new.code := 'RX-' || to_char(private.today(), 'YYYY') || '-' || lpad(nextval('public.complaint_code_seq')::text, 5, '0');
  new.response_days := (select response_days from public.departments where id = new.department_id);
  new.lat := round(new.lat::numeric, 2);
  new.lng := round(new.lng::numeric, 2);
  new.review_status := 'pending'; new.review_note := null; new.reviewed_at := null;
  new.department_status := 'awaiting'; new.department_status_source := 'citizen'; new.responded_on := null;
  new.citizen_status := 'unconfirmed'; new.was_contacted := null; new.is_satisfied := null;
  new.reopened_count := 0; new.created_at := now();
  return new;
end $$;
create trigger before_complaint before insert on public.complaints
  for each row execute function private.on_new_complaint();

create function private.after_new_complaint() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.event(new.id, 'filed', 'Complaint filed on ' ||
    (select name from public.portals where id = new.portal_id) || ' on ' || to_char(new.filed_at, 'DD Mon YYYY') || '.', 'citizen');
  perform private.event(new.id, 'recorded', 'Recorded on RexolveX. Waiting for proof review.', 'rexolvex');
  perform private.notify(new.user_id, new.id, 'Complaint recorded',
    new.code || ' is saved. Our team will check your proof next.');
  return null;
end $$;
create trigger after_complaint after insert on public.complaints
  for each row execute function private.after_new_complaint();

create function private.on_new_proof() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.kind = 'proof' and exists (
      select 1 from public.complaint_proofs f join public.complaints c on c.id = f.complaint_id
      where f.sha256 = new.sha256 and f.kind = 'proof' and c.id <> new.complaint_id and c.review_status <> 'rejected') then
    raise exception 'This proof image was already used for another complaint.';
  end if;
  if (select count(*) from public.complaint_proofs where complaint_id = new.complaint_id) >= 12 then
    raise exception 'A complaint can hold up to 12 files.';
  end if;
  new.uploaded_by := auth.uid(); new.created_at := now();
  return new;
end $$;
create trigger before_proof before insert on public.complaint_proofs
  for each row execute function private.on_new_proof();

-- Audit every change an admin makes to the lists
create function private.audit_list() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.log(lower(tg_op) || ' ' || tg_table_name, coalesce(new.name, old.name));
  return coalesce(new, old);
end $$;
create trigger audit_departments after insert or update or delete on public.departments for each row execute function private.audit_list();
create trigger audit_portals     after insert or update or delete on public.portals     for each row execute function private.audit_list();
create trigger audit_categories  after insert or update or delete on public.categories  for each row execute function private.audit_list();

-- ---------- 4. ROW LEVEL SECURITY -------------------------------------

do $$ declare t text; begin
  foreach t in array array['cities','categories','portals','departments','profiles','complaints','complaint_proofs',
    'complaint_events','department_replies','escalations','supports','notifications','flags','audit_log','ai_usage'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;
grant select on public.cities, public.categories, public.portals, public.departments to anon;
grant insert, update on public.categories, public.portals, public.departments to authenticated;
grant insert on public.complaints, public.complaint_proofs, public.flags, public.supports to authenticated;
grant delete on public.supports to authenticated;
grant usage on all sequences in schema public to authenticated;
revoke all on sequence public.complaint_code_seq from anon, authenticated;

create policy "read cities"      on public.cities      for select using (true);
create policy "read categories"  on public.categories  for select using (true);
create policy "read portals"     on public.portals     for select using (true);
create policy "read departments" on public.departments for select using (true);
create policy "admin adds"    on public.categories  for insert to authenticated with check (private.is_admin());
create policy "admin edits"   on public.categories  for update to authenticated using (private.is_admin()) with check (private.is_admin());
create policy "admin adds"    on public.portals     for insert to authenticated with check (private.is_admin());
create policy "admin edits"   on public.portals     for update to authenticated using (private.is_admin()) with check (private.is_admin());
create policy "admin adds"    on public.departments for insert to authenticated with check (private.is_admin());
create policy "admin edits"   on public.departments for update to authenticated using (private.is_admin()) with check (private.is_admin());

create policy "own profile or staff" on public.profiles for select to authenticated
  using (id = auth.uid() or private.is_staff());

create policy "own or staff" on public.complaints for select to authenticated
  using (user_id = auth.uid() or private.is_staff());
create policy "citizen adds" on public.complaints for insert to authenticated
  with check (user_id = auth.uid());

create policy "see proofs" on public.complaint_proofs for select to authenticated
  using (private.owns(complaint_id) or private.is_staff()
         or (kind = 'resolution' and private.dept_can_see(complaint_id)));
create policy "add proofs" on public.complaint_proofs for insert to authenticated
  with check (split_part(path, '/', 1) = auth.uid()::text and (
    (kind in ('proof','followup') and private.owns(complaint_id))
    or (kind = 'resolution' and private.dept_can_see(complaint_id))));

create policy "see events" on public.complaint_events for select to authenticated
  using (private.owns(complaint_id) or private.is_staff());
create policy "see replies" on public.department_replies for select to authenticated
  using (private.owns(complaint_id) or private.is_staff() or private.dept_can_see(complaint_id));
create policy "see escalations" on public.escalations for select to authenticated
  using (private.owns(complaint_id) or private.is_staff());

create policy "see own support" on public.supports for select to authenticated using (user_id = auth.uid());
create policy "add support" on public.supports for insert to authenticated with check (
  user_id = auth.uid() and not private.owns(complaint_id));
create policy "remove support" on public.supports for delete to authenticated using (user_id = auth.uid());

create policy "own notifications" on public.notifications for select to authenticated using (user_id = auth.uid());
create policy "see flags" on public.flags for select to authenticated using (private.is_staff() or reporter_id = auth.uid());
create policy "add flags" on public.flags for insert to authenticated with check (reporter_id = auth.uid() and status = 'open');
create policy "staff reads audit" on public.audit_log for select to authenticated using (private.is_staff());
create policy "own ai usage" on public.ai_usage for select to authenticated using (user_id = auth.uid());

-- ---------- 5. CITIZEN ACTIONS ----------------------------------------

create function public.update_my_profile(p_name text, p_city int, p_notify_status boolean, p_notify_reminders boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if length(trim(p_name)) < 2 then raise exception 'Please enter your name.'; end if;
  update public.profiles set full_name = left(trim(p_name), 80), city_id = p_city,
    notify_status = p_notify_status, notify_reminders = p_notify_reminders where id = auth.uid();
end $$;

create function public.mark_notifications_read() returns void
language sql security definer set search_path = '' as
$$ update public.notifications set is_read = true where user_id = auth.uid() and not is_read $$;

-- The citizen records what the department has done so far
create function public.report_department_status(p_id uuid, p_status text, p_on date, p_note text)
returns void language plpgsql security definer set search_path = '' as $$
declare c public.complaints;
begin
  c := private.my_complaint(p_id);
  if c.review_status = 'rejected' then raise exception 'This complaint was not accepted.'; end if;
  if p_status not in ('under_process','responded','closed') then raise exception 'Unknown status.'; end if;
  if p_on < c.filed_at or p_on > private.today() then raise exception 'The date must be between the filing date and today.'; end if;
  update public.complaints set department_status = p_status, department_status_source = 'citizen',
    responded_on = case when p_status = 'under_process' then responded_on else coalesce(responded_on, p_on) end where id = p_id;
  perform private.event(p_id, 'department_status', case p_status
      when 'under_process' then 'Department says it is working on it.'
      when 'responded' then 'Department responded.'
      else 'Department marked the complaint closed.' end
      || ' (' || to_char(p_on, 'DD Mon YYYY') || ', reported by citizen)'
      || case when length(trim(coalesce(p_note,''))) > 0 then ' ' || left(trim(p_note), 1000) else '' end, 'citizen');
  if p_status = 'closed' then
    perform private.notify(c.user_id, p_id, 'Was it really solved?', 'The department closed ' || c.code || '. Tell us if the problem is actually fixed.');
  end if;
end $$;

create function public.confirm_resolution(p_id uuid, p_status text, p_contacted boolean, p_satisfied boolean, p_note text)
returns void language plpgsql security definer set search_path = '' as $$
declare c public.complaints;
begin
  c := private.my_complaint(p_id);
  if c.review_status = 'rejected' then raise exception 'This complaint was not accepted.'; end if;
  if p_status not in ('resolved','partial','not_resolved') then raise exception 'Unknown status.'; end if;
  update public.complaints set citizen_status = p_status, was_contacted = p_contacted, is_satisfied = p_satisfied,
    reopened_count = reopened_count + case when p_status = 'not_resolved' and
      (c.citizen_status = 'resolved' or (c.department_status = 'closed' and c.citizen_status = 'unconfirmed')) then 1 else 0 end
    where id = p_id;
  perform private.event(p_id, 'citizen_status', case p_status when 'resolved' then 'Citizen confirms: resolved.'
      when 'partial' then 'Citizen says: partly resolved.' else 'Citizen says: not resolved.' end
      || case when length(trim(coalesce(p_note,''))) > 0 then ' ' || left(trim(p_note), 1000) else '' end, 'citizen');
end $$;

create function public.add_followup(p_id uuid, p_note text, p_remind date)
returns void language plpgsql security definer set search_path = '' as $$
declare c public.complaints;
begin
  c := private.my_complaint(p_id);
  if length(trim(coalesce(p_note,''))) < 3 and p_remind is null then raise exception 'Write a note or choose a reminder date.'; end if;
  if p_remind is not null and p_remind <= private.today() then raise exception 'Choose a reminder date after today.'; end if;
  if p_remind is not null then update public.complaints set remind_on = p_remind where id = p_id; end if;
  if length(trim(coalesce(p_note,''))) >= 3 then
    perform private.event(p_id, 'followup', left(trim(p_note), 1000), 'citizen'); end if;
end $$;

create function public.add_escalation(p_id uuid, p_portal int, p_ticket text, p_filed date)
returns void language plpgsql security definer set search_path = '' as $$
declare c public.complaints;
begin
  c := private.my_complaint(p_id);
  if p_filed < c.filed_at or p_filed > private.today() then raise exception 'The date must be between the filing date and today.'; end if;
  insert into public.escalations(complaint_id, portal_id, ticket_no, filed_at)
  values (p_id, p_portal, nullif(trim(coalesce(p_ticket,'')), ''), p_filed);
  perform private.event(p_id, 'escalated', 'Escalated to ' || (select name from public.portals where id = p_portal)
    || ' on ' || to_char(p_filed, 'DD Mon YYYY')
    || coalesce('. Reference: ' || nullif(trim(coalesce(p_ticket,'')), ''), '') || '.', 'citizen');
end $$;

-- After "more information needed"
create function public.resubmit_complaint(p_id uuid, p_description text, p_ticket text)
returns void language plpgsql security definer set search_path = '' as $$
declare c public.complaints;
begin
  c := private.my_complaint(p_id);
  if c.review_status <> 'more_info' then raise exception 'This complaint is not waiting for information.'; end if;
  update public.complaints set review_status = 'pending', description = trim(p_description),
    ticket_no = coalesce(nullif(upper(trim(coalesce(p_ticket,''))), ''), ticket_no) where id = p_id;
  perform private.event(p_id, 'resubmitted', 'Citizen sent the requested information.', 'citizen');
end $$;

-- A citizen can remove a complaint only while it is not part of public numbers
create function public.withdraw_complaint(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.complaints;
begin
  c := private.my_complaint(p_id);
  if c.review_status = 'approved' then raise exception 'Approved complaints are part of public numbers and cannot be withdrawn.'; end if;
  delete from public.complaints where id = p_id;
end $$;

create function public.delete_my_account() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Please sign in.'; end if;
  delete from auth.users where id = auth.uid();
end $$;

create function public.ai_use() returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if auth.uid() is null then raise exception 'Please sign in.'; end if;
  insert into public.ai_usage(user_id, day, used) values (auth.uid(), private.today(), 1)
  on conflict (user_id, day) do update set used = public.ai_usage.used + 1 returning used into n;
  if n > 30 then raise exception 'Daily AI limit reached. Please try again tomorrow.'; end if;
  return n;
end $$;

-- ---------- 6. STAFF AND DEPARTMENT ACTIONS ---------------------------

create function public.review_complaint(p_id uuid, p_decision text, p_note text, p_fake boolean default false)
returns void language plpgsql security definer set search_path = '' as $$
declare c public.complaints; s int;
begin
  perform private.need_staff();
  select * into c from public.complaints where id = p_id for update;
  if c.id is null then raise exception 'Complaint not found.'; end if;
  if c.user_id = auth.uid() then raise exception 'You cannot review your own complaint.'; end if;
  if c.review_status not in ('pending','more_info') then raise exception 'This complaint is already reviewed.'; end if;
  if p_decision not in ('approved','rejected','more_info') then raise exception 'Unknown decision.'; end if;
  if p_decision <> 'approved' and length(trim(coalesce(p_note,''))) < 5 then raise exception 'Please write a reason for the citizen.'; end if;
  if p_decision = 'approved' and not exists (select 1 from public.complaint_proofs where complaint_id = p_id and kind = 'proof') then
    raise exception 'A complaint without proof cannot be approved.'; end if;
  update public.complaints set review_status = p_decision, review_note = nullif(trim(coalesce(p_note,'')), ''), reviewed_at = now() where id = p_id;
  if p_decision = 'approved' then
    update public.profiles set trust_score = least(100, trust_score + 5) where id = c.user_id;
    perform private.event(p_id, 'reviewed', 'Proof checked. Complaint verified by RexolveX.', 'rexolvex');
    perform private.notify(c.user_id, p_id, 'Complaint verified', c.code || ' now counts in the public report card.');
  elsif p_decision = 'rejected' then
    update public.profiles set trust_score = greatest(0, trust_score - case when p_fake then 25 else 5 end)
      where id = c.user_id returning trust_score into s;
    if s = 0 then
      update public.profiles set suspended = true where id = c.user_id and role = 'citizen';
      perform private.log('auto suspend', c.user_id::text);
    end if;
    perform private.event(p_id, 'reviewed', 'Not accepted: ' || trim(p_note), 'rexolvex');
    perform private.notify(c.user_id, p_id, 'Complaint not accepted', c.code || ': ' || trim(p_note));
  else
    perform private.event(p_id, 'reviewed', 'More information needed: ' || trim(p_note), 'rexolvex');
    perform private.notify(c.user_id, p_id, 'More information needed', c.code || ': ' || trim(p_note));
  end if;
  perform private.log('review ' || p_decision, c.code || case when p_fake then ' (fake proof)' else '' end);
end $$;

create function public.set_user(p_user uuid, p_role text, p_department int, p_suspended boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.need_admin();
  if p_user = auth.uid() then raise exception 'You cannot change your own role.'; end if;
  if p_role = 'department' and p_department is null then raise exception 'Choose the department for this account.'; end if;
  update public.profiles set role = p_role, department_id = case when p_role = 'department' then p_department end,
    suspended = p_suspended,
    trust_score = case when suspended and not p_suspended then greatest(trust_score, 25) else trust_score end
    where id = p_user;
  perform private.log('user updated', (select email from public.profiles where id = p_user) || ' -> ' || p_role
    || case when p_suspended then ', suspended' else '' end);
end $$;

create function public.close_flag(p_flag uuid, p_remove boolean, p_note text)
returns void language plpgsql security definer set search_path = '' as $$
declare f public.flags; c public.complaints;
begin
  perform private.need_staff();
  select * into f from public.flags where id = p_flag for update;
  if f.id is null or f.status <> 'open' then raise exception 'This report is already closed.'; end if;
  select * into c from public.complaints where id = f.complaint_id;
  if p_remove then
    if length(trim(coalesce(p_note,''))) < 5 then raise exception 'Please write a reason for the citizen.'; end if;
    update public.complaints set review_status = 'rejected', review_note = trim(p_note), reviewed_at = now() where id = c.id;
    perform private.event(c.id, 'reviewed', 'Removed after a report: ' || trim(p_note), 'rexolvex');
    perform private.notify(c.user_id, c.id, 'Complaint removed', c.code || ': ' || trim(p_note));
  end if;
  update public.flags set status = case when p_remove then 'actioned' else 'dismissed' end where id = p_flag;
  perform private.log(case when p_remove then 'flag actioned' else 'flag dismissed' end, c.code);
end $$;

-- What a department account sees: no citizen name, email or private proof
create function public.department_inbox()
returns table (id uuid, code text, title text, description text, category text, city text, area text,
  portal text, ticket_no text, filed_at date, response_days int, department_status text, citizen_status text, replies bigint)
language sql stable security definer set search_path = '' as $$
  select c.id, c.code, c.title, c.description, k.name, t.name, c.area, p.name, c.ticket_no, c.filed_at, c.response_days,
    c.department_status, c.citizen_status, (select count(*) from public.department_replies r where r.complaint_id = c.id)
  from public.complaints c join public.categories k on k.id = c.category_id
  join public.cities t on t.id = c.city_id join public.portals p on p.id = c.portal_id
  where c.review_status = 'approved' and c.department_id = private.my_department()
  order by c.filed_at
$$;

create function public.department_reply(p_id uuid, p_body text, p_status text)
returns void language plpgsql security definer set search_path = '' as $$
declare c public.complaints;
begin
  if not private.dept_can_see(p_id) then raise exception 'This complaint is not assigned to your department.'; end if;
  if p_status not in ('under_process','responded','closed') then raise exception 'Unknown status.'; end if;
  select * into c from public.complaints where id = p_id for update;
  insert into public.department_replies(complaint_id, author_id, body) values (p_id, auth.uid(), trim(p_body));
  update public.complaints set department_status = p_status, department_status_source = 'official',
    responded_on = coalesce(responded_on, private.today()) where id = p_id;
  perform private.event(p_id, 'department_reply', 'Official reply'
    || case when p_status = 'closed' then ' and marked closed' else '' end || ': ' || trim(p_body), 'department');
  perform private.notify(c.user_id, p_id, case when p_status = 'closed' then 'Was it really solved?' else 'Department replied' end,
    case when p_status = 'closed' then 'The department closed ' || c.code || '. Tell us if the problem is actually fixed.'
         else 'There is an official reply on ' || c.code || '.' end);
  perform private.log('department reply', c.code);
end $$;

-- ---------- 7. PUBLIC NUMBERS (anonymous, verified complaints only) ----

create function public.department_stats(p_from date default null, p_to date default null, p_city int default null,
  p_category int default null, p_province text default null)
returns table (department_id int, total bigint, awaiting bigint, under_process bigint, responded bigint, closed bigint,
  resolved bigint, partial bigint, not_resolved bigint, unconfirmed bigint, overdue bigint, reopened bigint,
  official bigint, avg_days numeric)
language sql stable security definer set search_path = '' as $$
  select c.department_id, count(*),
    count(*) filter (where c.department_status = 'awaiting'),
    count(*) filter (where c.department_status = 'under_process'),
    count(*) filter (where c.department_status = 'responded'),
    count(*) filter (where c.department_status = 'closed'),
    count(*) filter (where c.citizen_status = 'resolved'),
    count(*) filter (where c.citizen_status = 'partial'),
    count(*) filter (where c.citizen_status = 'not_resolved'),
    count(*) filter (where c.citizen_status = 'unconfirmed'),
    count(*) filter (where c.response_days is not null and c.responded_on is null and c.citizen_status <> 'resolved'
                       and c.filed_at + c.response_days < private.today()),
    count(*) filter (where c.reopened_count > 0),
    count(*) filter (where c.department_status_source = 'official'),
    round(avg(c.responded_on - c.filed_at), 1)
  from public.complaints c join public.cities t on t.id = c.city_id
  where c.review_status = 'approved'
    and (p_from is null or c.filed_at >= p_from) and (p_to is null or c.filed_at <= p_to)
    and (p_city is null or c.city_id = p_city) and (p_category is null or c.category_id = p_category)
    and (p_province is null or t.province = p_province)
  group by c.department_id
$$;

create function public.monthly_trend(p_department int default null, p_months int default 6)
returns table (month date, total bigint, responded bigint, resolved bigint)
language sql stable security definer set search_path = '' as $$
  select m::date, count(c.id), count(c.responded_on), count(c.id) filter (where c.citizen_status = 'resolved')
  from generate_series(date_trunc('month', private.today()) - make_interval(months => least(greatest(p_months, 1), 24) - 1),
                       date_trunc('month', private.today()), interval '1 month') m
  left join public.complaints c on date_trunc('month', c.filed_at) = m and c.review_status = 'approved'
    and (p_department is null or c.department_id = p_department)
  group by m order by m
$$;

create function public.breakdown(p_by text, p_department int default null)
returns table (label text, total bigint)
language sql stable security definer set search_path = '' as $$
  select case when p_by = 'city' then t.name else k.name end, count(*)
  from public.complaints c join public.cities t on t.id = c.city_id join public.categories k on k.id = c.category_id
  where c.review_status = 'approved' and (p_department is null or c.department_id = p_department)
  group by 1 order by 2 desc, 1 limit 8
$$;

create function public.trending(p_city int default null)
returns table (category text, icon text, city text, this_week bigint, last_week bigint)
language sql stable security definer set search_path = '' as $$
  select k.name, k.icon, t.name,
    count(*) filter (where c.created_at > now() - interval '7 days'),
    count(*) filter (where c.created_at <= now() - interval '7 days')
  from public.complaints c join public.cities t on t.id = c.city_id join public.categories k on k.id = c.category_id
  where c.review_status = 'approved' and c.created_at > now() - interval '14 days' and (p_city is null or c.city_id = p_city)
  group by 1, 2, 3 order by 4 desc, 5 desc limit 30
$$;

create function public.hotspots(p_category int default null, p_department int default null, p_days int default null)
returns table (lat double precision, lng double precision, city text, area text, category text, total bigint, unresolved bigint)
language sql stable security definer set search_path = '' as $$
  select coalesce(c.lat, t.lat), coalesce(c.lng, t.lng), t.name, min(initcap(c.area)),
    mode() within group (order by k.name), count(*), count(*) filter (where c.citizen_status <> 'resolved')
  from public.complaints c join public.cities t on t.id = c.city_id join public.categories k on k.id = c.category_id
  where c.review_status = 'approved' and (p_category is null or c.category_id = p_category)
    and (p_department is null or c.department_id = p_department)
    and (p_days is null or c.filed_at > private.today() - p_days)
  group by 1, 2, 3 limit 500
$$;

create function public.public_feed(p_city int default null, p_category int default null, p_department int default null)
returns table (id uuid, code text, category text, icon text, department text, city text, area text, filed_at date,
  response_days int, responded_on date, department_status text, citizen_status text, supporters bigint, i_support boolean, is_mine boolean)
language sql stable security definer set search_path = '' as $$
  select c.id, c.code, k.name, k.icon, d.short_name, t.name, c.area, c.filed_at, c.response_days, c.responded_on,
    c.department_status, c.citizen_status, (select count(*) from public.supports s where s.complaint_id = c.id),
    exists (select 1 from public.supports s where s.complaint_id = c.id and s.user_id = auth.uid()),
    coalesce(c.user_id = auth.uid(), false)
  from public.complaints c join public.categories k on k.id = c.category_id
  join public.cities t on t.id = c.city_id join public.departments d on d.id = c.department_id
  where c.review_status = 'approved' and (p_city is null or c.city_id = p_city)
    and (p_category is null or c.category_id = p_category) and (p_department is null or c.department_id = p_department)
  order by c.created_at desc limit 100
$$;

create function public.same_problem_count(p_city int, p_category int, p_area text)
returns table (in_city bigint, in_area bigint)
language sql stable security definer set search_path = '' as $$
  select count(*), count(*) filter (where lower(trim(c.area)) = lower(trim(p_area)))
  from public.complaints c where c.review_status = 'approved' and c.city_id = p_city and c.category_id = p_category
$$;

-- ---------- 8. DAILY JOB : reminders and deadline alerts ---------------

create function private.daily_job() returns void
language plpgsql security definer set search_path = '' as $$
declare c record; d date := private.today();
begin
  for c in select x.*, x.filed_at + x.response_days as due from public.complaints x
           where x.review_status = 'approved' and x.responded_on is null and x.citizen_status <> 'resolved'
             and x.response_days is not null and x.filed_at + x.response_days in (d + 2, d - 1) loop
    if c.due = d + 2 then
      perform private.notify(c.user_id, c.id, 'Deadline in 2 days', c.code || ' should get a reply by ' || to_char(c.due, 'DD Mon') || '.', true);
    else
      perform private.event(c.id, 'overdue', 'Response deadline passed with no reply.', 'rexolvex');
      perform private.notify(c.user_id, c.id, 'No reply on time', c.code || ' passed its deadline. You can escalate it now.', true);
    end if;
  end loop;
  for c in select * from public.complaints where remind_on <= d loop
    perform private.notify(c.user_id, c.id, 'Follow-up reminder', 'You asked us to remind you about ' || c.code || '.', true);
    update public.complaints set remind_on = null where id = c.id;
  end loop;
end $$;

do $$ begin
  create extension if not exists pg_cron;
  perform cron.schedule('rexolvex-daily', '0 4 * * *', 'select private.daily_job()');  -- 9:00 am Pakistan time
exception when others then
  raise notice 'pg_cron is off. Turn it on in Database > Extensions, then run: select cron.schedule(''rexolvex-daily'', ''0 4 * * *'', ''select private.daily_job()'');';
end $$;

-- ---------- 9. API PERMISSIONS ----------------------------------------

revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.department_stats(date,date,int,int,text), public.monthly_trend(int,int), public.breakdown(text,int),
  public.trending(int), public.hotspots(int,int,int), public.public_feed(int,int,int), public.same_problem_count(int,int,text)
  to anon, authenticated;
grant execute on function public.update_my_profile(text,int,boolean,boolean), public.mark_notifications_read(),
  public.report_department_status(uuid,text,date,text), public.confirm_resolution(uuid,text,boolean,boolean,text),
  public.add_followup(uuid,text,date), public.add_escalation(uuid,int,text,date), public.resubmit_complaint(uuid,text,text),
  public.withdraw_complaint(uuid), public.delete_my_account(), public.ai_use(), public.review_complaint(uuid,text,text,boolean),
  public.set_user(uuid,text,int,boolean), public.close_flag(uuid,boolean,text), public.department_inbox(),
  public.department_reply(uuid,text,text) to authenticated;

revoke execute on all functions in schema private from public;
grant execute on function private.my_role(), private.is_staff(), private.is_admin(), private.my_department(),
  private.owns(uuid), private.dept_can_see(uuid), private.can_read_file(text) to anon, authenticated;

-- ---------- 10. PRIVATE STORAGE FOR PROOF ------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('proofs', 'proofs', false, 20971520, array['image/jpeg','image/png','image/webp','image/heic','video/mp4','video/quicktime'])
on conflict (id) do nothing;
create policy "rexolvex upload own folder" on storage.objects for insert to authenticated
  with check (bucket_id = 'proofs' and split_part(name, '/', 1) = auth.uid()::text);
create policy "rexolvex read allowed" on storage.objects for select to authenticated
  using (bucket_id = 'proofs' and private.can_read_file(name));
create policy "rexolvex delete own" on storage.objects for delete to authenticated
  using (bucket_id = 'proofs' and split_part(name, '/', 1) = auth.uid()::text);

alter publication supabase_realtime add table public.notifications;

-- ---------- 11. STARTING DATA (real places and channels, no fake complaints)

insert into public.cities(name, province, lat, lng) values
('Islamabad','Islamabad',33.6844,73.0479),('Rawalpindi','Punjab',33.5651,73.0169),('Lahore','Punjab',31.5204,74.3587),
('Faisalabad','Punjab',31.4504,73.1350),('Multan','Punjab',30.1575,71.5249),('Gujranwala','Punjab',32.1877,74.1945),
('Sialkot','Punjab',32.4945,74.5229),('Sargodha','Punjab',32.0836,72.6711),('Bahawalpur','Punjab',29.3956,71.6836),
('Gujrat','Punjab',32.5731,74.1005),('Jhelum','Punjab',32.9405,73.7276),('Sahiwal','Punjab',30.6682,73.1114),
('Karachi','Sindh',24.8607,67.0011),('Hyderabad','Sindh',25.3960,68.3578),('Sukkur','Sindh',27.7052,68.8574),
('Larkana','Sindh',27.5570,68.2028),('Peshawar','Khyber Pakhtunkhwa',34.0151,71.5249),('Mardan','Khyber Pakhtunkhwa',34.1986,72.0404),
('Abbottabad','Khyber Pakhtunkhwa',34.1688,73.2215),('Swat','Khyber Pakhtunkhwa',34.7717,72.3602),
('Quetta','Balochistan',30.1798,66.9750),('Gwadar','Balochistan',25.1264,62.3225),
('Muzaffarabad','Azad Kashmir',34.3700,73.4711),('Mirpur','Azad Kashmir',33.1484,73.7518),('Gilgit','Gilgit-Baltistan',35.9208,74.3144);

insert into public.categories(name, icon) values
('Electricity','electricity'),('Gas','gas'),('Water supply','water'),('Sanitation and garbage','garbage'),('Roads','road'),
('Streetlights','light'),('Police','police'),('Documents and ID','document'),('Health','health'),('Education','education'),
('Telecom and internet','telecom'),('Banking','bank'),('Transport','transport'),('Other','other');

insert into public.portals(name, kind, description, url, helpline, ticket_pattern, ticket_example, is_escalation) values
('Pakistan Citizen''s Portal','portal','Federal and provincial departments, run by the Prime Minister''s Performance Delivery Unit.','https://citizenportal.gov.pk',null,'^[A-Z]{2,4}[0-9]{6}-?[0-9]{5,10}$','KP210121-87871970',true),
('Wafaqi Mohtasib','portal','Federal Ombudsman. Free of cost. Hears complaints against federal agencies.','https://mohtasib.gov.pk','1055',null,null,true),
('NEPRA','portal','Electricity regulator. For complaints against electricity companies.','https://www.nepra.org.pk','051-2013200',null,null,true),
('PTA','portal','Telecom regulator. Complain to your operator first, then here.','https://complaint.pta.gov.pk/CMS/','0800-55055',null,null,true),
('SBP Sunwai','portal','State Bank portal for complaints about banks.','https://sunwai.sbp.org.pk','021-111-727-273',null,null,false),
('Banking Mohtasib','portal','Banking Ombudsman. When a bank gives no reply in 45 days or the reply is not satisfactory.','http://www.bankingmohtasib.gov.pk',null,null,null,true),
('Department app or website','portal','The department''s own complaint form or app.',null,null,null,null,false),
('Helpline call','offline','Complaint made on a phone call.',null,null,null,null,false),
('Email','offline','Complaint sent by email.',null,null,null,null,false),
('In person or by post','offline','Written application given at an office or posted.',null,null,null,null,false);

insert into public.departments(name, short_name, sector, description, website, helpline, escalate_to, response_days, response_source)
select v.name, v.short, v.sector, v.descr, v.web, v.help, (select id from public.portals where name = v.esc), v.days,
  case when v.days = 30 then 'https://www.mohtasib.gov.pk/Detail/YzYwMmQxZTItMjk0NC00MjA2LWFjMWMtOWVmNmYzNWNhZGUy'
       when v.days = 45 then 'https://sunwai.sbp.org.pk/faq.html' end
from (values
('Lahore Electric Supply Company','LESCO','Electricity','Electricity distribution in Lahore region.','https://www.lesco.gov.pk','118','NEPRA',30),
('Islamabad Electric Supply Company','IESCO','Electricity','Electricity distribution in Islamabad and Rawalpindi region.','https://www.iesco.com.pk','118','NEPRA',30),
('Faisalabad Electric Supply Company','FESCO','Electricity','Electricity distribution in Faisalabad region.','https://www.fesco.com.pk','118','NEPRA',30),
('Gujranwala Electric Power Company','GEPCO','Electricity','Electricity distribution in Gujranwala region.','https://www.gepco.com.pk','118','NEPRA',30),
('Multan Electric Power Company','MEPCO','Electricity','Electricity distribution in southern Punjab.','https://www.mepco.com.pk','118','NEPRA',30),
('Peshawar Electric Supply Company','PESCO','Electricity','Electricity distribution in Khyber Pakhtunkhwa.','https://www.pesco.gov.pk','118','NEPRA',30),
('Hyderabad Electric Supply Company','HESCO','Electricity','Electricity distribution in Hyderabad region.','https://www.hesco.gov.pk','118','NEPRA',30),
('Sukkur Electric Power Company','SEPCO','Electricity','Electricity distribution in Sukkur region.','https://www.sepco.com.pk','118','NEPRA',30),
('Quetta Electric Supply Company','QESCO','Electricity','Electricity distribution in Balochistan.','https://www.qesco.com.pk','118','NEPRA',30),
('K-Electric','K-Electric','Electricity','Electricity generation and distribution in Karachi.','https://www.ke.com.pk','118','NEPRA',null),
('Sui Northern Gas Pipelines','SNGPL','Gas','Gas supply in Punjab, Khyber Pakhtunkhwa and Islamabad.','https://www.sngpl.com.pk','1199','Wafaqi Mohtasib',30),
('Sui Southern Gas Company','SSGC','Gas','Gas supply in Sindh and Balochistan.','https://www.ssgc.com.pk','1199','Wafaqi Mohtasib',30),
('National Database and Registration Authority','NADRA','Documents','CNIC, B-Form and family records.','https://www.nadra.gov.pk',null,'Wafaqi Mohtasib',30),
('Directorate General of Immigration and Passports','Passport Office','Documents','Passports and immigration services.','https://dgip.gov.pk',null,'Wafaqi Mohtasib',30),
('Capital Development Authority','CDA','Municipal','Roads, water, sanitation and planning in Islamabad.','https://www.cda.gov.pk',null,'Wafaqi Mohtasib',30),
('Pakistan Post','Pakistan Post','Transport and post','National postal service.','https://www.pakpost.gov.pk',null,'Wafaqi Mohtasib',30),
('Pakistan Railways','Railways','Transport and post','National rail service.','https://www.pakrail.gov.pk',null,'Wafaqi Mohtasib',30),
('Islamabad Police','Islamabad Police','Police','Policing in the federal capital.',null,null,'Pakistan Citizen''s Portal',null),
('Punjab Police','Punjab Police','Police','Policing in Punjab.','https://punjabpolice.gov.pk',null,'Pakistan Citizen''s Portal',null),
('Sindh Police','Sindh Police','Police','Policing in Sindh.','https://www.sindhpolice.gov.pk',null,'Pakistan Citizen''s Portal',null),
('Khyber Pakhtunkhwa Police','KP Police','Police','Policing in Khyber Pakhtunkhwa.','https://kppolice.gov.pk',null,'Pakistan Citizen''s Portal',null),
('Balochistan Police','Balochistan Police','Police','Policing in Balochistan.',null,null,'Pakistan Citizen''s Portal',null),
('WASA Lahore','WASA Lahore','Water and sanitation','Water supply and sewerage in Lahore.',null,null,'Pakistan Citizen''s Portal',null),
('WASA Rawalpindi','WASA Rawalpindi','Water and sanitation','Water supply and sewerage in Rawalpindi.',null,null,'Pakistan Citizen''s Portal',null),
('Karachi Water and Sewerage Corporation','KWSC','Water and sanitation','Water supply and sewerage in Karachi.',null,null,'Pakistan Citizen''s Portal',null),
('Lahore Waste Management Company','LWMC','Water and sanitation','Garbage collection in Lahore.',null,null,'Pakistan Citizen''s Portal',null),
('Rawalpindi Waste Management Company','RWMC','Water and sanitation','Garbage collection in Rawalpindi.',null,null,'Pakistan Citizen''s Portal',null),
('Sindh Solid Waste Management Board','SSWMB','Water and sanitation','Garbage collection in Karachi and Sindh.',null,null,'Pakistan Citizen''s Portal',null),
('Local municipal office','Municipal office','Municipal','Town, tehsil or metropolitan office of your city.',null,null,'Pakistan Citizen''s Portal',null),
('Provincial health department','Health dept.','Health','Public hospitals and health units.',null,null,'Pakistan Citizen''s Portal',null),
('Provincial education department','Education dept.','Education','Public schools and colleges.',null,null,'Pakistan Citizen''s Portal',null),
('Jazz','Jazz','Telecom','Mobile and internet operator.','https://jazz.com.pk','111','PTA',null),
('Zong','Zong','Telecom','Mobile and internet operator.','https://www.zong.com.pk','310','PTA',null),
('Telenor Pakistan','Telenor','Telecom','Mobile and internet operator.','https://www.telenor.com.pk','345','PTA',null),
('Ufone','Ufone','Telecom','Mobile and internet operator.','https://www.ufone.com','333','PTA',null),
('PTCL','PTCL','Telecom','Landline and broadband operator.','https://ptcl.com.pk','1218','PTA',null),
('Habib Bank Limited','HBL','Banking','Commercial bank.','https://www.hbl.com',null,'Banking Mohtasib',45),
('United Bank Limited','UBL','Banking','Commercial bank.','https://www.ubldigital.com',null,'Banking Mohtasib',45),
('MCB Bank','MCB','Banking','Commercial bank.','https://www.mcb.com.pk',null,'Banking Mohtasib',45),
('National Bank of Pakistan','NBP','Banking','Commercial bank.','https://www.nbp.com.pk',null,'Banking Mohtasib',45),
('Allied Bank','ABL','Banking','Commercial bank.','https://www.abl.com',null,'Banking Mohtasib',45),
('Meezan Bank','Meezan','Banking','Islamic commercial bank.','https://www.meezanbank.com',null,'Banking Mohtasib',45),
('Bank Alfalah','Alfalah','Banking','Commercial bank.','https://www.bankalfalah.com',null,'Banking Mohtasib',45)
) as v(name, short, sector, descr, web, help, esc, days);

-- =====================================================================
--  DONE. After you sign up in the app, make yourself admin with:
--  update public.profiles set role = 'admin' where email = 'YOUR_EMAIL';
-- =====================================================================
