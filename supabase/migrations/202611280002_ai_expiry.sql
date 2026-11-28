-- Run only in hosted Supabase. Cleanup keeps generated previews transient.
create extension if not exists pg_cron with schema pg_catalog;
select cron.schedule('dwellio-transient-ai-cleanup','* * * * *','select public.ai_cleanup();');
