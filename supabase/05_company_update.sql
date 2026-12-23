-- RexolveX: company logos, user page, and the full "ask a company" steps.
-- Run once, after avatar_update.txt. Safe to run again.

-- ---------- 1. Company logos (only the admin can add them) --------------
alter table public.departments add column if not exists logo text;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('logos', 'logos', true, 2097152, array['image/png'])
on conflict (id) do update set public = true, file_size_limit = 2097152, allowed_mime_types = array['image/png'];
drop policy if exists "rexolvex logo add" on storage.objects;
create policy "rexolvex logo add" on storage.objects for insert to authenticated with check (bucket_id = 'logos' and private.is_admin());
drop policy if exists "rexolvex logo see" on storage.objects;
create policy "rexolvex logo see" on storage.objects for select to authenticated using (bucket_id = 'logos' and private.is_admin());
drop policy if exists "rexolvex logo delete" on storage.objects;
create policy "rexolvex logo delete" on storage.objects for delete to authenticated using (bucket_id = 'logos' and private.is_admin());

-- ---------- 2. Public user page. No email, no full name -----------------
create or replace function public.user_card(p_username text)
returns table (avatar text, joined timestamptz, posts bigint, solved bigint, likes bigint, comments bigint)
language sql stable security definer set search_path = '' as $$
  select case when not p.suspended then p.avatar end, p.created_at,
    (select count(*) from public.complaints c where c.user_id = p.id and c.review_status = 'approved'),
    (select count(*) from public.complaints c where c.user_id = p.id and c.review_status = 'approved' and c.citizen_status = 'resolved'),
    (select count(*) from public.supports s join public.complaints c on c.id = s.complaint_id where c.user_id = p.id and c.review_status = 'approved'),
    (select count(*) from public.comments m join public.complaints c on c.id = m.complaint_id where m.user_id = p.id and c.review_status = 'approved')
  from public.profiles p where p.username = lower(p_username)
$$;

-- ---------- 3. Asking a company: ask, wait, remind, answer --------------
alter table public.company_notices add column if not exists reminded_at timestamptz;
alter table public.company_notices add column if not exists reminders int not null default 0;

drop function if exists public.notices_of(int);
create function public.notices_of(p_department int default null)
returns table (id bigint, department_id int, company text, open_posts int, message text, sent_at timestamptz, reply text, replied_at timestamptz,
  reminded_at timestamptz, reminders int)
language sql stable security definer set search_path = '' as $$
  select n.id, n.department_id, d.short_name, n.open_posts, n.message, n.sent_at, n.reply, n.replied_at, n.reminded_at, n.reminders
  from public.company_notices n join public.departments d on d.id = n.department_id
  where p_department is null or n.department_id = p_department order by n.sent_at desc limit 200
$$;

-- Companies with real unsolved posts that nobody asked about yet. Sample posts are left out.
create or replace function public.to_ask()
returns table (department_id int, open bigint, oldest date)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.need_staff();
  return query
  select c.department_id, count(*), min(c.filed_at)
  from public.complaints c
  where c.review_status = 'approved' and c.citizen_status <> 'resolved' and c.code not like 'RS-%'
    and not exists (select 1 from public.company_notices n where n.department_id = c.department_id
      and (n.replied_at is null or n.sent_at > c.created_at))
  group by c.department_id order by 2 desc, 3;
end $$;

create or replace function public.remind_notice(p_id bigint)
returns void language plpgsql security definer set search_path = '' as $$
declare n public.company_notices; d text;
begin
  perform private.need_staff();
  select * into n from public.company_notices where id = p_id for update;
  if n.id is null then raise exception 'Notice not found.'; end if;
  if n.replied_at is not null then raise exception 'This company has already answered.'; end if;
  if coalesce(n.reminded_at, n.sent_at) > now() - interval '3 days' then raise exception 'Wait 3 days before the next reminder.'; end if;
  update public.company_notices set reminded_at = now(), reminders = n.reminders + 1 where id = p_id;
  select short_name into d from public.departments where id = n.department_id;
  perform private.log('company reminder', d || ', reminder ' || n.reminders + 1);
end $$;

-- ---------- 4. Permissions ----------------------------------------------
revoke execute on function public.user_card(text), public.notices_of(int), public.to_ask(), public.remind_notice(bigint) from public, anon, authenticated;
grant execute on function public.user_card(text), public.notices_of(int) to anon, authenticated;
grant execute on function public.to_ask(), public.remind_notice(bigint) to authenticated;
notify pgrst, 'reload schema';

select 'Company update ready' as result;
