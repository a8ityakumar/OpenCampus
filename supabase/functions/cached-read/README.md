# OpenCampus Redis Caching (`cached-read` Edge Function)

Server-side read-through caching using **Upstash Redis (REST API)** inside a Supabase Edge Function.
No Redis credentials are ever stored in the Flutter app.

## Cached Resources
| Resource | Key Pattern | TTL | Invalidation |
| --- | --- | --- | --- |
| `app_config` | `oc:app_config:v1` | `300s` (5m) | TTL expiry or staff invalidation |
| `feed` (page 1, limit 20) | `oc:feed:p1:{all\|image\|video\|document\|audio\|text}:v1` | `30s` | Automatic on create/delete/pin/like/bookmark + TTL |

If Upstash secrets are missing or the Edge Function isn't deployed yet, the Flutter app automatically falls back straight to Supabase Postgres.

## Setup (Free Tier)

1. **Create an Upstash Redis database** at https://console.upstash.com (free tier).
   Copy:
   - `UPSTASH_REDIS_REST_URL`
   - `UPSTASH_REDIS_REST_TOKEN`

2. **Add secrets in Supabase** (CLI or Dashboard → Project Settings → Edge Functions → Secrets):
   ```bash
   supabase secrets set \
     UPSTASH_REDIS_REST_URL="https://YOUR-DB.upstash.io" \
     UPSTASH_REDIS_REST_TOKEN="YOUR-TOKEN"
   ```

3. **Deploy the Edge Function**:
   ```bash
   supabase functions deploy cached-read --no-verify-jwt
   ```

4. **Verify cache HIT / MISS**:
   ```bash
   # First call -> X-Cache: MISS
   curl -i -X POST \
     "https://iauztdmldrdayrkpodqw.supabase.co/functions/v1/cached-read" \
     -H "Content-Type: application/json" \
     -H "apikey: YOUR_PUBLISHABLE_KEY" \
     -d '{"resource":"app_config"}'

   # Second call (within 300s) -> X-Cache: HIT
   ```
