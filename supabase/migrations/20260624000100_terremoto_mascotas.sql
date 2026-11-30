-- Terremoto: dimensión "subject" (persona | mascota) + especie.
-- Reusa la infraestructura segura (RLS + RPCs SECURITY DEFINER) de la migración base.
alter table public.eq_reports add column if not exists subject text not null default 'person'
  check (subject in ('person','pet'));
alter table public.eq_reports add column if not exists species text;
create index if not exists eq_reports_subject_idx on public.eq_reports(subject) where not is_hidden;

create or replace function public.eq_create_report(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.eq_reports;
begin
  if coalesce(trim(p->>'full_name'),'') = '' then
    raise exception 'El nombre es obligatorio';
  end if;
  insert into public.eq_reports(
    subject, species, full_name, age, gender, last_seen_location, last_seen_at,
    description, photo_url, reporter_name, reporter_contact, relationship)
  values (
    case when p->>'subject' = 'pet' then 'pet' else 'person' end,
    left(p->>'species',40),
    left(trim(p->>'full_name'),120),
    nullif(regexp_replace(coalesce(p->>'age',''), '\D','','g'),'')::int,
    left(p->>'gender',20),
    left(p->>'last_seen_location',200),
    left(p->>'last_seen_at',60),
    left(p->>'description',1500),
    left(p->>'photo_url',500),
    left(p->>'reporter_name',120),
    left(p->>'reporter_contact',120),
    left(p->>'relationship',60))
  returning * into r;
  return jsonb_build_object('id', r.id, 'manage_token', r.manage_token);
end $$;

drop function if exists public.eq_list_reports(text,text,int,int);
create or replace function public.eq_list_reports(
  p_search text default null, p_status text default null,
  p_limit int default 60, p_offset int default 0, p_subject text default 'person')
returns table(
  id uuid, created_at timestamptz, subject text, species text, full_name text, age int, gender text,
  last_seen_location text, last_seen_at text, description text, photo_url text,
  relationship text, status text, status_note text, updates_count bigint)
language sql security definer set search_path = public stable as $$
  select r.id, r.created_at, r.subject, r.species, r.full_name, r.age, r.gender,
         r.last_seen_location, r.last_seen_at, r.description, r.photo_url, r.relationship,
         r.status, r.status_note,
         (select count(*) from public.eq_updates u where u.report_id = r.id and not u.is_hidden)
  from public.eq_reports r
  where not r.is_hidden
    and (p_subject is null or p_subject = 'all' or r.subject = p_subject)
    and (p_status is null or p_status = 'all' or r.status = p_status)
    and (p_search is null or p_search = '' or r.search_text like '%'||lower(p_search)||'%')
  order by (r.status = 'missing') desc, r.created_at desc
  limit greatest(1, least(coalesce(p_limit,60), 100)) offset greatest(0, coalesce(p_offset,0));
$$;

create or replace function public.eq_get_report(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public stable as $$
declare j jsonb;
begin
  select to_jsonb(x) into j from (
    select r.id, r.created_at, r.subject, r.species, r.full_name, r.age, r.gender,
           r.last_seen_location, r.last_seen_at, r.description, r.photo_url, r.relationship,
           r.reporter_name, r.reporter_contact, r.status, r.status_note,
           coalesce((select jsonb_agg(to_jsonb(u2)) from (
             select u.created_at, u.kind, u.note, u.location
             from public.eq_updates u
             where u.report_id = r.id and not u.is_hidden
             order by u.created_at desc) u2), '[]'::jsonb) as updates
    from public.eq_reports r
    where r.id = p_id and not r.is_hidden) x;
  return j;
end $$;

drop function if exists public.eq_stats();
create or replace function public.eq_stats(p_subject text default 'person')
returns jsonb language sql security definer set search_path = public stable as $$
  select jsonb_build_object(
    'total',          count(*),
    'missing',        count(*) filter (where status='missing'),
    'found_safe',     count(*) filter (where status='found_safe'),
    'found_deceased', count(*) filter (where status='found_deceased'))
  from public.eq_reports
  where not is_hidden and (p_subject is null or p_subject = 'all' or subject = p_subject);
$$;

grant execute on function public.eq_list_reports(text,text,int,int,text) to anon, authenticated;
grant execute on function public.eq_stats(text)                          to anon, authenticated;
