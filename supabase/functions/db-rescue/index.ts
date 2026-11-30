// Edge function de emergencia: conecta DIRECTO a Postgres (no via PostgREST)
// y mata queries colgadas con pg_cancel_backend / pg_terminate_backend.

import { serve } from "https://deno.land/std@0.208.0/http/server.ts";
import postgres from "https://deno.land/x/postgresjs@v3.4.4/mod.js";

const DB_URL = Deno.env.get("SUPABASE_DB_URL") || Deno.env.get("DATABASE_URL");

serve(async (req) => {
  if (!DB_URL) {
    return new Response(JSON.stringify({ error: "no DB_URL env" }), { status: 500 });
  }

  const url = new URL(req.url);
  const mode = url.searchParams.get("mode") || "diagnose";

  const sql = postgres(DB_URL, { max: 1, idle_timeout: 5, max_lifetime: 10 });

  try {
    if (mode === "diagnose") {
      const rows = await sql`
        SELECT pid, usename, state,
               EXTRACT(EPOCH FROM (now() - query_start))::int AS seconds,
               substring(query, 1, 200) AS query_preview
        FROM pg_stat_activity
        WHERE state IN ('active','idle in transaction')
          AND pid <> pg_backend_pid()
          AND now() - query_start > interval '15 seconds'
        ORDER BY query_start ASC
        LIMIT 50
      `;
      return new Response(JSON.stringify({ mode, count: rows.length, rows }), {
        headers: { "Content-Type": "application/json" },
      });
    }

    if (mode === "kill") {
      // Cancel: queries colgadas >30s
      const cancelled = await sql`
        SELECT pid, pg_cancel_backend(pid) AS cancelled
        FROM pg_stat_activity
        WHERE state = 'active'
          AND pid <> pg_backend_pid()
          AND now() - query_start > interval '30 seconds'
      `;
      // Terminate: idle in transaction >60s (los que mantienen locks)
      const terminated = await sql`
        SELECT pid, pg_terminate_backend(pid) AS terminated
        FROM pg_stat_activity
        WHERE state = 'idle in transaction'
          AND pid <> pg_backend_pid()
          AND now() - state_change > interval '60 seconds'
      `;
      return new Response(JSON.stringify({ mode, cancelled, terminated }), {
        headers: { "Content-Type": "application/json" },
      });
    }

    return new Response(JSON.stringify({ error: "mode must be diagnose|kill" }), { status: 400 });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e).slice(0, 500) }), { status: 500 });
  } finally {
    await sql.end({ timeout: 5 });
  }
});
