-- RexolveX: profile pictures. Run once, after final_update.txt. Safe to run again.

alter table public.profiles add column if not exists avatar text;

-- Public pictures, 2 MB at most. Everyone can see them, only the owner can add or delete.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 2097152, array['image/png'])
on conflict (id) do update set public = true, file_size_limit = 2097152, allowed_mime_types = array['image/png'];

drop policy if exists "rexolvex avatar add" on storage.objects;
create policy "rexolvex avatar add" on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and split_part(name, '/', 1) = auth.uid()::text and private.my_role() is not null);
drop policy if exists "rexolvex avatar see own" on storage.objects;
create policy "rexolvex avatar see own" on storage.objects for select to authenticated
  using (bucket_id = 'avatars' and split_part(name, '/', 1) = auth.uid()::text);
drop policy if exists "rexolvex avatar delete own" on storage.objects;
create policy "rexolvex avatar delete own" on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and split_part(name, '/', 1) = auth.uid()::text);

create or replace function public.set_avatar(p_path text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if private.my_role() is null then raise exception 'Your account cannot do this.'; end if;
  if p_path is not null and p_path !~ ('^' || auth.uid()::text || '/[0-9]+\.png$') then raise exception 'This picture cannot be used.'; end if;
  update public.profiles set avatar = p_path where id = auth.uid();
end $$;

-- The feed and the comments now also return the picture. Blocked users show no picture.
drop function if exists public.posts(text,text,text,int,int,int,uuid);
create function public.posts(p_sort text default 'new', p_search text default null, p_username text default null,
  p_city int default null, p_category int default null, p_department int default null, p_id uuid default null)
returns table (id uuid, code text, username text, title text, body text, photo text, category text, icon text,
  department_id int, department text, city text, area text, filed_at date, response_days int, responded_on date,
  department_status text, citizen_status text, likes bigint, comments bigint, i_like boolean, is_mine boolean, created_at timestamptz,
  asked_at timestamptz, answered_at timestamptz, avatar text)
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
      coalesce(c.user_id = auth.uid(), false) as is_mine, c.created_at, n.sent_at as asked_at, n.replied_at as answered_at,
      case when not p.suspended then p.avatar end as avatar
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

drop function if exists public.post_comments(uuid);
create function public.post_comments(p_id uuid)
returns table (id text, author text, body text, is_official boolean, is_mine boolean, created_at timestamptz, avatar text)
language sql stable security definer set search_path = '' as $$
  select m.id::text, p.username, m.body, false, coalesce(m.user_id = auth.uid(), false), m.created_at, case when not p.suspended then p.avatar end
  from public.comments m join public.profiles p on p.id = m.user_id join public.complaints c on c.id = m.complaint_id
  where c.id = p_id and c.review_status = 'approved'
  union all
  select r.id::text, d.short_name, r.body, true, false, r.created_at, null
  from public.department_replies r join public.complaints c on c.id = r.complaint_id join public.departments d on d.id = c.department_id
  where c.id = p_id and c.review_status = 'approved'
  order by 6
$$;

revoke execute on function public.set_avatar(text), public.post_comments(uuid), public.posts(text,text,text,int,int,int,uuid) from public, anon, authenticated;
grant execute on function public.post_comments(uuid), public.posts(text,text,text,int,int,int,uuid) to anon, authenticated;
grant execute on function public.set_avatar(text) to authenticated;
notify pgrst, 'reload schema';

select 'Profile pictures ready' as result, count(*) as posts_working from public.posts();
