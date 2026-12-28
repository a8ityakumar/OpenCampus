// Supabase Edge Function: cached-read
// Upstash Redis read-through cache for OpenCampus public feed (page 1) and app_config.
//
// Required secrets (set via Supabase Dashboard or CLI):
//   UPSTASH_REDIS_REST_URL
//   UPSTASH_REDIS_REST_TOKEN
// Provided automatically by Supabase Edge Runtime:
//   SUPABASE_URL
//   SUPABASE_ANON_KEY

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

const FEED_TTL_SECONDS = 30;
const APP_CONFIG_TTL_SECONDS = 300;
const ALLOWED_MEDIA_KINDS = new Set(["image", "video", "document", "audio", "text"]);
const FEED_CACHE_KEYS = [
  "oc:feed:p1:all:v1",
  "oc:feed:p1:image:v1",
  "oc:feed:p1:video:v1",
  "oc:feed:p1:document:v1",
  "oc:feed:p1:audio:v1",
  "oc:feed:p1:text:v1",
];
const APP_CONFIG_CACHE_KEY = "oc:app_config:v1";

const PROFILE_COLS =
  "id, username, display_name, campus_tag, bio, status_note, website_url, avatar_url, role, is_verified, banner_url";
const LEGACY_PROFILE_COLS =
  "id, username, display_name, campus_tag, bio, status_note, website_url, avatar_url";

function postSelect(includeExtended: boolean): string {
  const profileCols = includeExtended ? PROFILE_COLS : LEGACY_PROFILE_COLS;
  const extendedCols = includeExtended ? "is_pinned, media_urls," : "";
  return `
    id,
    author_id,
    caption,
    media_url,
    storage_path,
    media_kind,
    file_name,
    file_size_bytes,
    mime_type,
    ${extendedCols}
    created_at,
    profiles!posts_author_id_fkey(${profileCols}),
    post_likes(user_id),
    post_bookmarks(user_id),
    comments(count)
  `;
}

function getRedisConfig(): { url: string; token: string } | null {
  const url = Deno.env.get("UPSTASH_REDIS_REST_URL")?.trim().replace(/\/+$/, "");
  const token = Deno.env.get("UPSTASH_REDIS_REST_TOKEN")?.trim();
  if (!url || !token) return null;
  return { url, token };
}

async function redisGet(key: string): Promise<string | null> {
  const cfg = getRedisConfig();
  if (!cfg) return null;
  try {
    const res = await fetch(`${cfg.url}/get/${encodeURIComponent(key)}`, {
      headers: { Authorization: `Bearer ${cfg.token}` },
      signal: AbortSignal.timeout(1500),
    });
    if (!res.ok) return null;
    const json = (await res.json()) as { result?: string | null };
    return typeof json.result === "string" ? json.result : null;
  } catch {
    return null;
  }
}

async function redisSetEx(
  key: string,
  value: string,
  ttlSeconds: number,
): Promise<void> {
  const cfg = getRedisConfig();
  if (!cfg) return;
  try {
    await fetch(`${cfg.url}/pipeline`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${cfg.token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify([["SET", key, value, "EX", String(ttlSeconds)]]),
      signal: AbortSignal.timeout(1500),
    });
  } catch {
    // Cache writes are best-effort.
  }
}

async function redisDel(keys: string[]): Promise<void> {
  const cfg = getRedisConfig();
  if (!cfg || keys.length === 0) return;
  try {
    await fetch(`${cfg.url}/pipeline`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${cfg.token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify([["DEL", ...keys]]),
      signal: AbortSignal.timeout(1500),
    });
  } catch {
    // Cache invalidation is best-effort.
  }
}

function jsonResponse(
  payload: unknown,
  status = 200,
  cacheStatus: "HIT" | "MISS" | "BYPASS" | "INVALIDATED" = "BYPASS",
  cacheControl = "public, max-age=0, s-maxage=30, stale-while-revalidate=60",
): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      ...CORS_HEADERS,
      "Content-Type": "application/json; charset=utf-8",
      "Vary": "Accept-Encoding",
      "Cache-Control": cacheStatus === "INVALIDATED" || status >= 400
        ? "no-store"
        : cacheControl,
      "X-Cache": cacheStatus,
    },
  });
}

function getSupabaseClient(authHeader: string | null) {
  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  return createClient(supabaseUrl, supabaseAnonKey, {
    global: authHeader ? { headers: { Authorization: authHeader } } : undefined,
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

async function fetchPublicFeedFromDb(
  supabase: ReturnType<typeof createClient>,
  mediaKind: string | null,
  limit: number,
): Promise<unknown[]> {
  const end = limit - 1;
  const run = async (includeExtended: boolean) => {
    let query = supabase.from("posts").select(postSelect(includeExtended));
    if (mediaKind) {
      query = query.eq("media_kind", mediaKind);
    }
    if (includeExtended) {
      return await query
        .order("is_pinned", { ascending: false })
        .order("created_at", { ascending: false })
        .range(0, end);
    }
    return await query
      .order("created_at", { ascending: false })
      .range(0, end);
  };

  let res = await run(true);
  if (res.error) {
    const msg = (res.error.message ?? "").toLowerCase();
    const code = res.error.code ?? "";
    if (
      code === "42703" ||
      code === "PGRST204" ||
      msg.includes("does not exist") ||
      msg.includes("could not find")
    ) {
      res = await run(false);
    }
  }
  if (res.error) throw res.error;
  return Array.isArray(res.data) ? res.data : [];
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }

  try {
    let body: Record<string, unknown> = {};
    if (req.method === "POST") {
      try {
        body = (await req.json()) as Record<string, unknown>;
      } catch {
        body = {};
      }
    }

    const url = new URL(req.url);
    const action = String(body.action ?? url.searchParams.get("action") ?? "get")
      .trim()
      .toLowerCase();
    const resource = String(
      body.resource ?? url.searchParams.get("resource") ?? "",
    )
      .trim()
      .toLowerCase();

    const authHeader = req.headers.get("Authorization");
    const supabase = getSupabaseClient(authHeader);

    // Best-effort cache invalidation triggered after authenticated writes.
    if (action === "invalidate") {
      const { data: userData } = await supabase.auth.getUser();
      if (!userData?.user) {
        return jsonResponse({ error: "Unauthorized" }, 401, "BYPASS");
      }
      if (resource === "app_config") {
        // Restrict app_config invalidation to staff accounts only.
        const { data: profile } = await supabase
          .from("profiles")
          .select("role")
          .eq("id", userData.user.id)
          .maybeSingle();
        const role = String(profile?.role ?? "").toLowerCase();
        if (role !== "owner" && role !== "admin") {
          return jsonResponse({ error: "Forbidden" }, 403, "BYPASS");
        }
        await redisDel([APP_CONFIG_CACHE_KEY]);
        return jsonResponse(
          { ok: true, invalidated: [APP_CONFIG_CACHE_KEY] },
          200,
          "INVALIDATED",
        );
      }
      await redisDel(FEED_CACHE_KEYS);
      return jsonResponse(
        { ok: true, invalidated: FEED_CACHE_KEYS },
        200,
        "INVALIDATED",
      );
    }

    const hasRedis = getRedisConfig() !== null;

    if (resource === "app_config") {
      if (hasRedis) {
        const cached = await redisGet(APP_CONFIG_CACHE_KEY);
        if (cached) {
          return jsonResponse(
            { data: JSON.parse(cached), cache: "HIT" },
            200,
            "HIT",
            "public, max-age=0, s-maxage=300, stale-while-revalidate=600",
          );
        }
      }
      const { data, error } = await supabase
        .from("app_config")
        .select("*")
        .limit(1);
      if (error) {
        return jsonResponse({ error: error.message }, 500, "BYPASS");
      }
      const row = Array.isArray(data) && data.length > 0 ? data[0] : null;
      if (hasRedis && row !== null) {
        await redisSetEx(
          APP_CONFIG_CACHE_KEY,
          JSON.stringify(row),
          APP_CONFIG_TTL_SECONDS,
        );
      }
      return jsonResponse(
        { data: row, cache: hasRedis ? "MISS" : "BYPASS" },
        200,
        hasRedis ? "MISS" : "BYPASS",
        "public, max-age=0, s-maxage=300, stale-while-revalidate=600",
      );
    }

    if (resource === "feed") {
      const rawKind = String(
        body.media_kind ?? url.searchParams.get("media_kind") ?? "",
      )
        .trim()
        .toLowerCase();
      const mediaKind = ALLOWED_MEDIA_KINDS.has(rawKind) ? rawKind : null;
      const cacheKey = `oc:feed:p1:${mediaKind ?? "all"}:v1`;

      if (hasRedis) {
        const cached = await redisGet(cacheKey);
        if (cached) {
          return jsonResponse(
            { data: JSON.parse(cached), cache: "HIT" },
            200,
            "HIT",
            "public, max-age=0, s-maxage=300, stale-while-revalidate=600",
          );
        }
      }

      // Always query the shared public feed cache with the anon client (no user JWT)
      // so user-private RLS rows (e.g. bookmarks) are never cached or leaked across accounts.
      const publicSupabase = getSupabaseClient(null);
      const rows = await fetchPublicFeedFromDb(publicSupabase, mediaKind, 20);
      if (hasRedis) {
        await redisSetEx(cacheKey, JSON.stringify(rows), FEED_TTL_SECONDS);
      }
      return jsonResponse(
        { data: rows, cache: hasRedis ? "MISS" : "BYPASS" },
        200,
        hasRedis ? "MISS" : "BYPASS",
      );
    }

    return jsonResponse(
      { error: "Unknown resource. Use 'feed' or 'app_config'." },
      400,
      "BYPASS",
    );
  } catch (err) {
    const message = err instanceof Error ? err.message : "Internal error";
    return jsonResponse({ error: message }, 500, "BYPASS");
  }
});
