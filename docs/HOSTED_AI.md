# Hosted AI — Android and iOS

The current personal test service runs in the existing Supabase project at the HTTPS address in `DWELLIO_API_URL`. The OnePlus 9R uses that hosted address. Its in-app authenticated connection check passed. After stopping the Mac processor and removing USB port forwarding, an authenticated HTTPS request from the phone also passed. USB is used for installation/automation only; normal use needs Wi-Fi or mobile data.

Projects, original photos, versions, AR arrangements and transcripts remain in the phone's local library. Only a requested AI preview or conversation sends its processing context online. No room library, photo-gallery sync or account-based project restore is provided.

## Android testing

Install `output/android/Dwellio-test.apk`, **0.8.0 (8)**, as an update. The OnePlus was configured on 0.7.0 and retains those settings when updated. It is already configured with the hosted URL and its private service code. Keep **Settings → Optional AI processor → Enable online AI** enabled. Create a room, add a photo and save; then use **AI photo render** or **Live conversation**. Camera/microphone access is requested when the relevant feature is used. No Mac, local server, cable, tunnel or local Wi-Fi network is required after setup.

The service code is personal test access, stored in the app's private settings; do not publish it or embed it in an APK. A fresh phone needs the operator's HTTPS URL and its own authorized configuration. OpenAI keys stay in server secrets. This is a personal test deployment, not an unrestricted public AI API.

## Free-hosting limits

Supabase's free Edge workers have a 150-second wall-clock limit and a 2-second CPU allowance. Live conversations deliberately end after **up to two minutes**; the app keeps the transcript and lets the user start another session. The relay keeps its worker alive until socket cleanup, closes the provider connection and records a closed lease. Image processing has a 125-second provider deadline. A long/failed provider call can still have incurred usage; it is never automatically regenerated.

Current operator defaults: five image attempts and twenty conversation sessions per service identity per rolling 24 hours, five global in-flight previews and two concurrent conversations. Quota/idempotency records survive worker restarts. Additional users and longer calls require a reviewed hosting/access plan; the current setup does not promise production uptime. [Supabase runtime limits](https://supabase.com/docs/guides/functions/limits).

## Temporary processing data

- Input photos are checked, stripped of EXIF/text metadata and forwarded from worker memory; input images and full room briefs are not written to the processing ledger.
- Generated previews and short unverified observations are temporarily held in the private `ai_processing_jobs` table so the phone can poll/download across worker restarts. They expire after approximately 30 minutes. Server access checks also deny expired downloads immediately.
- `dwellio-transient-ai-cleanup` runs every minute and clears expired generated output/observations. Opaque job IDs, digests, owner hashes and status timestamps remain for one day to prevent duplicate paid submissions. Voice-session records contain opaque IDs, owner hashes and open/close timestamps, with no audio or transcript.
- Both operational tables have RLS enabled, with no `anon` or `authenticated` table/RPC access. The hosted handler validates the private service code and scopes every result lookup to its owner hash. The service-role credential is server-only.
- These are processing buffers, not project sync. Supabase/OpenAI infrastructure, backup and provider-retention policies still apply; expiry is not a promise of secure erasure from provider backups.

## Redeploy

The following migrations are already applied to this project's hosted database. Do not apply them again blindly:

1. `supabase/migrations/202611280001_hosted_ai.sql` — private operational tables, atomic quota claims and cleanup function.
2. `supabase/migrations/202611280002_ai_expiry.sql` — scheduled cleanup via `pg_cron`.

Only these runtime values were uploaded to Supabase server secrets: `OPENAI_API_KEY`, `DWELLIO_SERVICE_TOKEN`, image/text/Realtime/transcription model names, and daily quotas. Never upload the entire development `.env` or put a provider/admin key into the app. Secrets can be updated with `supabase secrets set --env-file` using a temporary owner-only file containing just those allowed values; remove the temporary file before deploying source.

With the Supabase CLI signed in:

```sh
npx supabase functions deploy ai-processor --remote=YOUR_PROJECT_REF --no-verify-jwt --use-api
```

The gateway JWT check is disabled because this personal processor independently validates a high-entropy service code. This does not make generation public. The separate `delete-account` function still validates the user's account JWT and password.

The function imports only its TypeScript source and the public `assets/catalog.json`. It has no filesystem-based room library. Shopping refreshes only trusted exact-SKU IKEA listings and falls back to labeled recorded prices; other sellers need an authorized feed integration.

## Verification

- Sixteen Deno checks cover request validation, privacy boundaries, metadata removal, exact-product pricing, owner isolation, result expiry and one-time provider submission.
- Thirty-four isolated PostgreSQL/PGlite checks cover private grants/RPC access, idempotency, conflicts, quotas, active-session leases, expiry and cleanup.
- Hosted checks generated a synthetic-room JPEG and received Realtime PCM audio plus a transcript. No personal photo or phone microphone recording was used by setup.
- The live cleanup job is enabled and has completed successfully. Anonymous/authenticated direct reads and preview-RPC execution are denied.
- Android release/lint, 22 Kotlin tests, 21 Swift tests and the unsigned iOS device build pass. The app saved the hosted connection successfully; the phone's HTTPS request after local shutdown proved that the route works without the Mac processor or port forwarding. The phone locked before a repeated UI check, so that second probe used its system HTTPS client.

Evidence is in `output/verification/native/hosted-ai`. Real microphone acoustics, AR accuracy and your own room-photo outcome remain device checks. Account verification/recovery email codes still require the separately pending SMTP setup; OpenAI configuration does not configure email delivery.
