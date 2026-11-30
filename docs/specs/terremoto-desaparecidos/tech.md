# Tech — Terremoto desaparecidos

## Arquitectura
Página **estática autocontenida** (`public/terremoto/index.html`), desacoplada del SPA de
noticias para máxima disponibilidad: HTML+CSS inline, JS módulo que llama a Supabase
(cliente desde `esm.sh`) usando solo la **anon key** (pública). Si el SPA principal falla,
el tablero de emergencia sigue operativo.

## Base de datos (Supabase / Postgres)
Migración: `supabase/migrations/20260624000000_terremoto_desaparecidos.sql`.

- Tablas: `eq_reports`, `eq_updates` (append-only).
- **RLS activado y SIN políticas** en ambas tablas → el anon key **no** puede leer/escribir directo.
- Todo el acceso pasa por funciones **SECURITY DEFINER** (RPC), con `grant execute` a `anon`:
  - `eq_create_report(jsonb)` → inserta y devuelve `{id, manage_token}`.
  - `eq_list_reports(search,status,limit,offset)` → columnas seguras (sin token ni contacto).
  - `eq_get_report(uuid)` → detalle + historial (incluye contacto del reportante).
  - `eq_add_update(report_id,kind,note,location,contact)` → pista/avistamiento.
  - `eq_set_status(id,token,status,note)` → cambia estado solo si la `manage_token` coincide.
  - `eq_flag_report(id)` → +1 flag; con 5, `is_hidden=true`.
  - `eq_stats()` → contadores.
- Índices: `created_at`, `status` (parcial), y **GIN trigram** (`pg_trgm`) sobre `search_text`
  para búsqueda con comodín eficiente bajo carga.
- Storage: bucket público `eq-photos` (insert anon, lectura pública). Cliente limita a imagen ≤ 5 MB.

## Seguridad verificada
- `manage_token` no aparece en `eq_list_reports`. ✅
- Token inválido → `eq_set_status` lanza error. ✅
- `select` directo a `eq_reports` → bloqueado por RLS. ✅
- Página usa solo anon key (sin `service_role`). ✅
- Render de datos de usuario con `textContent` (sin `innerHTML`) → sin XSS.

## Subdominio y routing
- `vercel.json`: rewrite por **host** `terremotovzla.contextoclaro.com` → `/terremoto/index.html`.
- `middleware.js`: bypass para ese host (el middleware corre antes que los rewrites).
- Fallback siempre disponible en `https://www.contextoclaro.com/terremoto`.

## Pasos manuales de despliegue (requieren cuenta del usuario)
1. Vercel → proyecto → *Settings → Domains* → añadir `terremotovzla.contextoclaro.com`.
2. DNS del dominio: CNAME `terremotovzla` → `cname.vercel-dns.com`.
3. `vercel --prod` (o push a `main`).

## Alta disponibilidad
- Auto-refresco cada 25 s (poll) + al volver el foco; sin dependencia de WebSockets.
- Página cacheable en el edge de Vercel; Postgres con índices para lectura rápida.
- Moderación pasiva (flag→auto-ocultar) evita intervención manual en caliente.
