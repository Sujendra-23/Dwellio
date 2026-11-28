# Optional AI processing with local projects

The current Android test phone uses the [hosted HTTPS service](HOSTED_AI.md): no Mac or USB is needed for normal use. The instructions below describe the optional **local development** processor. They are not required to test the configured OnePlus from Wi-Fi/mobile data.

Photos, layout suggestions, editing, history and backup transfer work without a server. AI images use the optional personal FastAPI processor in `server/`.

1. Add `OPENAI_API_KEY` to the project's `.env` on the server computer. Never enter this provider key in the phone app. Supabase account settings are separate; see [Accounts](ACCOUNTS.md).
2. Run `./tool/run_server`. It listens on localhost port 8877. A private service access code is created at `~/.cache/dwellio-service/access-code.txt`, unless `DWELLIO_SERVICE_TOKEN` supplies a code of at least 24 characters. Keep the code private.
3. For USB Android testing, enable USB debugging and run `adb reverse tcp:8877 tcp:8877`.
4. In **Settings → Optional AI processor**, enter `http://127.0.0.1:8877` and the service access code. Check the connection, enable online AI and save. iOS Simulator can reach the Mac at that address. A physical iPhone needs a reachable HTTPS service with valid TLS; release apps allow cleartext only for loopback testing.
5. Add a room photo, tap **AI preview**, review the notice and confirm. The photo/brief/layout goes to your processor and OpenAI. The finished version downloads into local storage. **Show original photo** compares the result with its input. Failed previews leave the previous version intact.

No remote project library exists. Optional account identity and delivery profiles use Supabase separately; see [Accounts](ACCOUNTS.md). Photos, briefs and results use temporary processing buffers; results expire nominally after 30 minutes. Multipart handling can spool temporary files during a request. A private SQLite ledger keeps opaque request IDs, hashes, quota and status metadata for one day to prevent duplicate paid submissions; it contains no room photo, name or brief. Server restarts invalidate uncollected results. Your OpenAI account's provider retention rules still apply.

Requests are saved on the phone before submission. **Resume** checks the same request; **Forget request** clears the local pending record. Forgetting does not cancel/refund a provider call already underway. Failed or uncertain paid calls are not automatically regenerated. Default quota: five requests per day. Run one processor worker.

Server configuration: `DWELLIO_SERVICE_TOKEN`, `DWELLIO_DAILY_GENERATIONS`, `DWELLIO_STATE_DIR`, `OPENAI_IMAGE_MODEL`, `OPENAI_TEXT_MODEL`. Use models enabled for your account. App builds never read API keys or service codes from `.env`.

Shopping requests send exact SKU, country and optional postal code, with no room photo. Operators can add authorized seller feeds through `DWELLIO_OFFER_FEED_FILE` and `DWELLIO_RETAILER_HOSTS`. Only connected sellers are compared; shipping, taxes and checkout availability are not inferred.

## Live multilingual conversation

Use the same processor URL and access code, enable **online AI**, then open a room → **Live conversation**. Choose Auto detect or a preferred language and tap **Start voice** (microphone permission) or **Text only**. Supported preferences are English, Hindi, Telugu, Tamil, Kannada, Malayalam, Marathi, Bengali, Gujarati, Urdu, Spanish, French, German, Italian, Portuguese, Arabic, Japanese, Korean and Mandarin, plus automatic detection. Speech recognition quality varies by language, accent, microphone and network.

Voice streams 24 kHz mono PCM over the authenticated `/api/realtime` WebSocket. Your processor relays it to OpenAI Realtime; the provider key stays on the server. No photos are included. Room measurements, item identifiers and current layout provide design context. Input transcription and streamed spoken/text replies appear on screen. Speak over a reply or tap **Interrupt** to stop it; **Mute** stops microphone capture while typed messages remain available. Backgrounding, closing or ending the screen closes the session, with no automatic reconnection.

Suggested budget, style, layout, move, rotate, replace, remove, undo and redo actions require **Apply** on a review card. They are checked against the exact current version and catalog region. A stale card cannot alter a newer design. AI cannot purchase anything or submit paid image jobs through voice tools.

Dwellio writes no audio recordings. Text transcripts save in the room's local conversation history and travel with manual project backups. Use **Saved conversations** to read, copy or delete them. Limits: 20 conversations per room, 200 turns per conversation, 6,000 characters per turn. Export a backup before removing history you want to retain. The processor holds audio/context in memory only; its quota ledger stores an opaque session ID, hashed owner and timestamp for one day. OpenAI's provider retention policies still apply.

Server defaults: `OPENAI_REALTIME_MODEL=gpt-realtime`, `OPENAI_REALTIME_TRANSCRIBE_MODEL=gpt-4o-mini-transcribe`, `DWELLIO_DAILY_VOICE_SESSIONS=20`, `DWELLIO_VOICE_SESSION_SECONDS=600` (maximum 10 minutes, maximum two concurrent sessions, 32 MiB incoming audio per session). These are separate from image-generation quotas. Realtime and transcription usage may incur API charges. Use a model enabled for your account and a host that supports long-lived WebSocket upgrades. Run exactly one server worker for the local concurrency cap.

Run protocol checks without paid calls: `server/.venv/bin/python -m unittest server.test_realtime -v`. They use a fake provider, not the user's OpenAI account.
