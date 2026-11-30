-- ═══════════════════════════════════════════════════════════════════════════
-- Terremoto Venezuela 2026 — Registro de personas desaparecidas (terremotovzla)
-- Diseño: tablas base BLOQUEADAS por RLS; todo el acceso público pasa por
-- funciones SECURITY DEFINER (RPC). Así el anon key nunca puede leer/escribir
-- columnas sensibles (manage_token) ni hacer UPDATE/DELETE arbitrario.
-- ═══════════════════════════════════════════════════════════════════════════
create extension if not exists pgcrypto;
create extension if not exists pg_trgm;

-- ── Tabla principal: reportes de desaparecidos ──────────────────────────────
create table if not exists public.eq_reports (
  id                 uuid primary key default gen_random_uuid(),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  full_name          text not null,
  age                int,
  gender             text,
  last_seen_location text,
  last_seen_at       text,
  description        text,
  photo_url          text,
  reporter_name      text,
  reporter_contact   text,
  relationship       text,
  status             text not null default 'missing'
                     check (status in ('missing','found_safe','found_deceased')),
  status_note        text,
  manage_token       uuid not null default gen_random_uuid(),
  is_hidden          boolean not null default false,
  flags              int not null default 0,
  search_text        text generated always as (
                       lower(coalesce(full_name,'') || ' ' ||
                             coalesce(last_seen_location,'') || ' ' ||
                             coalesce(description,''))
                     ) stored
);
create index if not exists eq_reports_status_idx  on public.eq_reports(status) where not is_hidden;
create index if not exists eq_reports_created_idx on public.eq_reports(created_at desc);
create index if not exists eq_reports_trgm_idx    on public.eq_reports using gin (search_text gin_trgm_ops);

-- ── Actualizaciones / avistamientos (append-only) ───────────────────────────
create table if not exists public.eq_updates (
  id         uuid primary key default gen_random_uuid(),
  report_id  uuid not null references public.eq_reports(id) on delete cascade,
  created_at timestamptz not null default now(),
  kind       text not null default 'info'
             check (kind in ('sighting','info','found_safe','found_deceased')),
  note       text,
  location   text,
  contact    text,
  is_hidden  boolean not null default false
);
create index if not exists eq_updates_report_idx on public.eq_updates(report_id, created_at desc);

-- ── RLS: bloquear acceso directo (sin políticas = sin acceso anon) ──────────
alter table public.eq_reports enable row level security;
alter table public.eq_updates enable row level security;
revoke all on public.eq_reports from anon, authenticated;
revoke all on public.eq_updates from anon, authenticated;

-- ── RPC: crear reporte → devuelve id + manage_token (secreto del familiar) ──
create or replace function public.eq_create_report(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.eq_reports;
begin
  if coalesce(trim(p->>'full_name'),'') = '' then
    raise exception 'El nombre es obligatorio';
  end if;
  insert into public.eq_reports(
    full_name, age, gender, last_seen_location, last_seen_at, description,
    photo_url, reporter_name, reporter_contact, relationship)
  values (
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

-- ── RPC: listar (columnas seguras, SIN contacto ni token) ───────────────────
create or replace function public.eq_list_reports(
  p_search text default null, p_status text default null,
  p_limit int default 60, p_offset int default 0)
returns table(
  id uuid, created_at timestamptz, full_name text, age int, gender text,
  last_seen_location text, last_seen_at text, description text, photo_url text,
  relationship text, status text, status_note text, updates_count bigint)
language sql security definer set search_path = public stable as $$
  select r.id, r.created_at, r.full_name, r.age, r.gender, r.last_seen_location,
         r.last_seen_at, r.description, r.photo_url, r.relationship, r.status, r.status_note,
         (select count(*) from public.eq_updates u where u.report_id = r.id and not u.is_hidden)
  from public.eq_reports r
  where not r.is_hidden
    and (p_status is null or p_status = 'all' or r.status = p_status)
    and (p_search is null or p_search = '' or r.search_text like '%'||lower(p_search)||'%')
  order by (r.status = 'missing') desc, r.created_at desc
  limit greatest(1, least(coalesce(p_limit,60), 100)) offset greatest(0, coalesce(p_offset,0));
$$;

-- ── RPC: detalle + historial de actualizaciones ─────────────────────────────
create or replace function public.eq_get_report(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public stable as $$
declare j jsonb;
begin
  select to_jsonb(x) into j from (
    select r.id, r.created_at, r.full_name, r.age, r.gender, r.last_seen_location,
           r.last_seen_at, r.description, r.photo_url, r.relationship,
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

-- ── RPC: agregar avistamiento / información (pista, no cambia estado oficial) ─
create or replace function public.eq_add_update(
  p_report_id uuid, p_kind text, p_note text, p_location text, p_contact text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.eq_reports where id = p_report_id and not is_hidden) then
    raise exception 'Reporte no encontrado';
  end if;
  insert into public.eq_updates(report_id, kind, note, location, contact)
  values (p_report_id,
    case when p_kind in ('sighting','info','found_safe','found_deceased') then p_kind else 'info' end,
    left(p_note,1000), left(p_location,200), left(p_contact,120));
  return true;
end $$;

-- ── RPC: cambiar estado OFICIAL (requiere manage_token del familiar) ────────
create or replace function public.eq_set_status(
  p_id uuid, p_token uuid, p_status text, p_note text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if p_status not in ('missing','found_safe','found_deceased') then
    raise exception 'Estado inválido';
  end if;
  update public.eq_reports
    set status = p_status, status_note = left(p_note,500), updated_at = now()
    where id = p_id and manage_token = p_token;
  if not found then raise exception 'Clave de gestión inválida'; end if;
  return true;
end $$;

-- ── RPC: reportar contenido inapropiado (auto-oculta con 5 flags) ───────────
create or replace function public.eq_flag_report(p_id uuid)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  update public.eq_reports
    set flags = flags + 1, is_hidden = (flags + 1 >= 5)
    where id = p_id;
  return true;
end $$;

-- ── RPC: estadísticas para los contadores ───────────────────────────────────
create or replace function public.eq_stats()
returns jsonb language sql security definer set search_path = public stable as $$
  select jsonb_build_object(
    'total',          count(*),
    'missing',        count(*) filter (where status='missing'),
    'found_safe',     count(*) filter (where status='found_safe'),
    'found_deceased', count(*) filter (where status='found_deceased'))
  from public.eq_reports where not is_hidden;
$$;

-- ── Permisos: solo ejecutar las RPC, nada de acceso directo ─────────────────
grant execute on function public.eq_create_report(jsonb)               to anon, authenticated;
grant execute on function public.eq_list_reports(text,text,int,int)    to anon, authenticated;
grant execute on function public.eq_get_report(uuid)                   to anon, authenticated;
grant execute on function public.eq_add_update(uuid,text,text,text,text) to anon, authenticated;
grant execute on function public.eq_set_status(uuid,uuid,text,text)    to anon, authenticated;
grant execute on function public.eq_flag_report(uuid)                  to anon, authenticated;
grant execute on function public.eq_stats()                           to anon, authenticated;

-- ── Storage: bucket público para fotos de identificación ────────────────────
insert into storage.buckets (id, name, public)
values ('eq-photos','eq-photos', true)
on conflict (id) do nothing;

drop policy if exists "eq_photos_anon_upload" on storage.objects;
create policy "eq_photos_anon_upload" on storage.objects
  for insert to anon with check (bucket_id = 'eq-photos');

drop policy if exists "eq_photos_public_read" on storage.objects;
create policy "eq_photos_public_read" on storage.objects
  for select to anon using (bucket_id = 'eq-photos');
