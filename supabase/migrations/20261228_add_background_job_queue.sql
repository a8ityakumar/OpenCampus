-- Lightweight transactional background job queue for OpenCampus.
-- Works on every Supabase plan with zero external extensions required.
-- Intended for async media cleanup, cache invalidation retries, and fan-out work.

create table if not exists public.background_jobs (
  id uuid primary key default gen_random_uuid(),
  job_type text not null check (
    job_type in ('media_cleanup', 'cache_invalidate', 'notification_fanout')
  ),
  payload jsonb not null default '{}'::jsonb,
  status text not null default 'pending' check (
    status in ('pending', 'processing', 'done', 'failed')
  ),
  attempts integer not null default 0,
  max_attempts integer not null default 5,
  last_error text,
  run_after timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists background_jobs_ready_idx
  on public.background_jobs (status, run_after, created_at)
  where status = 'pending';

-- Strictly lock the queue table to service_role / postgres workers.
alter table public.background_jobs enable row level security;

revoke all on public.background_jobs from anon, authenticated;
grant all on public.background_jobs to service_role;

-- Atomic worker claim using SKIP LOCKED so multiple workers can scale horizontally.
create or replace function public.claim_background_jobs(p_limit integer default 10)
returns setof public.background_jobs
language plpgsql
security definer
set search_path = ''
as $$
begin
  return query
  with picked as (
    select j.id
    from public.background_jobs j
    where j.status = 'pending'
      and j.run_after <= now()
      and j.attempts < j.max_attempts
    order by j.run_after asc, j.created_at asc
    limit greatest(1, least(coalesce(p_limit, 10), 100))
    for update skip locked
  )
  update public.background_jobs j
  set status = 'processing',
      attempts = j.attempts + 1,
      updated_at = now()
  from picked
  where j.id = picked.id
  returning j.*;
end;
$$;

revoke all on function public.claim_background_jobs(integer) from public, anon, authenticated;
grant execute on function public.claim_background_jobs(integer) to service_role;

-- Automatically enqueue async storage cleanup when a post with media is deleted.
create or replace function public.enqueue_post_media_cleanup()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if coalesce(old.storage_path, '') <> ''
     or coalesce(old.media_url, '') <> '' then
    insert into public.background_jobs (job_type, payload)
    values (
      'media_cleanup',
      jsonb_build_object(
        'post_id', old.id,
        'storage_path', old.storage_path,
        'media_url', old.media_url,
        'media_urls', old.media_urls
      )
    );
  end if;
  return old;
end;
$$;

drop trigger if exists enqueue_post_media_cleanup_trigger on public.posts;
create trigger enqueue_post_media_cleanup_trigger
  after delete on public.posts
  for each row execute function public.enqueue_post_media_cleanup();
