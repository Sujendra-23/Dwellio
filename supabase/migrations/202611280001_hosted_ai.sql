-- Operational AI jobs only: never a room library, input photo or conversation transcript.
begin;
create table public.ai_processing_jobs (
  id uuid primary key,
  owner_hash text not null check (owner_hash ~ '^[0-9a-f]{64}$'),
  digest text not null check (digest ~ '^[0-9a-f]{64}$'),
  status text not null check (status in ('RUNNING','COMPLETED','FAILED')),
  created_at timestamptz not null default now(),
  result_base64 text check (octet_length(result_base64) <= 12000000),
  notes text check (char_length(notes) <= 10000),
  error text check (char_length(error) <= 500)
);
create index ai_processing_jobs_owner_created on public.ai_processing_jobs(owner_hash,created_at);
create table public.ai_voice_sessions (
  id uuid primary key,
  owner_hash text not null check (owner_hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now(),
  closed_at timestamptz
);
create index ai_voice_sessions_owner_created on public.ai_voice_sessions(owner_hash,created_at);
alter table public.ai_processing_jobs enable row level security;
alter table public.ai_voice_sessions enable row level security;
revoke all on public.ai_processing_jobs, public.ai_voice_sessions from public,anon,authenticated;
grant select,insert,update,delete on public.ai_processing_jobs, public.ai_voice_sessions to service_role;

create function public.ai_cleanup() returns void language plpgsql security definer set search_path='' as $$
begin
  update public.ai_processing_jobs set status='FAILED',result_base64=null,notes=null,
    error='The temporary preview expired. Your previous design remains on the phone.'
    where created_at < now()-interval '30 minutes' and (status<>'FAILED' or result_base64 is not null or notes is not null);
  update public.ai_processing_jobs set status='FAILED',error='The preview did not finish. Check provider usage before requesting a new preview.'
    where status='RUNNING' and created_at < now()-interval '150 seconds';
  delete from public.ai_processing_jobs where created_at < now()-interval '1 day';
  delete from public.ai_voice_sessions where created_at < now()-interval '1 day';
end $$;
revoke all on function public.ai_cleanup() from public,anon,authenticated;
grant execute on function public.ai_cleanup() to service_role;

create function public.ai_claim_preview(job_id uuid,owner text,request_digest text,daily_limit integer default 5)
returns jsonb language plpgsql security definer set search_path='' as $$
declare previous public.ai_processing_jobs; total integer;
begin
  if owner !~ '^[0-9a-f]{64}$' or request_digest !~ '^[0-9a-f]{64}$' then raise exception 'Invalid request'; end if;
  perform pg_advisory_xact_lock(88772801);
  perform public.ai_cleanup();
  select * into previous from public.ai_processing_jobs where id=job_id;
  if found then
    if previous.owner_hash<>owner then return jsonb_build_object('error','not_found'); end if;
    if previous.digest<>request_digest then return jsonb_build_object('error','conflict'); end if;
    return jsonb_build_object('start',false,'status',previous.status);
  end if;
  select count(*) into total from public.ai_processing_jobs where owner_hash=owner and created_at>now()-interval '1 day';
  if total>=greatest(1,least(20,daily_limit)) then return jsonb_build_object('error','quota'); end if;
  select count(*) into total from public.ai_processing_jobs where status='RUNNING';
  if total>=5 then return jsonb_build_object('error','busy'); end if;
  insert into public.ai_processing_jobs(id,owner_hash,digest,status) values(job_id,owner,request_digest,'RUNNING');
  return jsonb_build_object('start',true,'status','RUNNING');
end $$;
revoke all on function public.ai_claim_preview(uuid,text,text,integer) from public,anon,authenticated;
grant execute on function public.ai_claim_preview(uuid,text,text,integer) to service_role;

create function public.ai_claim_voice(session_id uuid,owner text,daily_limit integer default 20)
returns boolean language plpgsql security definer set search_path='' as $$
declare total integer;
begin
  if owner !~ '^[0-9a-f]{64}$' then raise exception 'Invalid owner'; end if;
  perform pg_advisory_xact_lock(88772802);
  perform public.ai_cleanup();
  select count(*) into total from public.ai_voice_sessions where owner_hash=owner and created_at>now()-interval '1 day';
  if total>=greatest(1,least(100,daily_limit)) then return false; end if;
  select count(*) into total from public.ai_voice_sessions where closed_at is null and created_at>now()-interval '125 seconds';
  if total>=2 then return false; end if;
  insert into public.ai_voice_sessions(id,owner_hash) values(session_id,owner);
  return true;
end $$;
revoke all on function public.ai_claim_voice(uuid,text,integer) from public,anon,authenticated;
grant execute on function public.ai_claim_voice(uuid,text,integer) to service_role;
commit;
