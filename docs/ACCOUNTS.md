# Accounts and address-based recommendations

Accounts use Supabase Auth (email/password) and a private `delivery_profiles` table. Room photos, projects, AR captures and transcripts stay in the app's local project library. Signing in does not upload or restore rooms; logging out does not remove local rooms. This is the user's requested account/profile addition, with no project sync.

Accounts are optional. Signup collects email/password only; its initial display name is “Dwellio member” and can be changed in the optional address form. Both apps show an account summary after login, with **Back to rooms** and a separate **Add a shopping address** action. Country selection for browsing does not require login or a street address. No address row is created until the user explicitly saves a complete address; the existing ownership policies and address validation remain unchanged.

## Connect your project

1. Create/open your Supabase project. From its Connect dialog / API keys page, copy the **Project URL** and **publishable key**. Add these public settings to the root `.env`:

   ```env
   SUPABASE_URL=https://YOUR_PROJECT.supabase.co
   SUPABASE_PUBLISHABLE_KEY=sb_publishable_YOUR_PUBLIC_KEY
   ```

   A legacy `SUPABASE_ANON_KEY` with JWT role `anon` also works. Mobile builds reject secret/service-role keys. Provider/admin keys must never enter a phone build. `tool/native` reads only these public account variables from `.env`; it does not embed the file or other credentials. Android Studio/Xcode builds use the checked-in empty config unless you run `./tool/native stage` and build the staged workspace.

2. In Supabase → SQL Editor, run [`202611260001_accounts.sql`](../supabase/migrations/202611260001_accounts.sql) **once**. It creates only the delivery profile table, ownership rules and timestamp trigger. Do not apply migrations in `docs/legacy/`: those describe the retired project-sync backend. Row-level security lets each authenticated user read/write only their own profile; anonymous access is denied.

3. Keep email/password authentication enabled and email confirmation on. Configure a custom SMTP provider in Supabase's Authentication email settings. The current project's default email service only permits team recipients and blocks template customization on this new free project; enabling custom SMTP removes the template restriction without requiring a Supabase plan upgrade. See [Supabase email setup](https://supabase.com/docs/guides/auth/auth-smtp) and [the template restriction](https://supabase.com/changelog/46599-changes-to-email-template-customisation-on-free-tier).

   In Authentication → Email Templates, include `{{ .Token }}` in both **Confirm signup** and **Reset password** templates so users can enter the emailed code in the app. Example body:

   ```html
   <h2>Your Dwellio verification code</h2>
   <p>Enter this code in Dwellio: <strong>{{ .Token }}</strong></p>
   <p>If you did not request this, you can ignore this email.</p>
   ```

   The app also tells users they may confirm a signup email link and return to Log in. That permits an initial team-email signup test using the default email provider. Code entry and recovery still need the configured code templates; no real email delivery has been verified yet. Code-based recovery avoids mobile redirect configuration. After SMTP setup, the checked-in `supabase/config.toml` and `supabase/templates/` can apply both templates with `npx supabase config push --remote=YOUR_PROJECT_REF --yes`. Preview with `npx supabase config diff --remote=YOUR_PROJECT_REF` first. The config declares only the two email templates and the function's JWT setting; it does not contain SMTP passwords or a project-specific key.

4. Deploy [`supabase/functions/delete-account/index.ts`](../supabase/functions/delete-account/index.ts) as the **delete-account** Edge Function, alongside its `handler.ts` module. It validates the user JWT through Auth, rechecks the current password, then deletes that user with the server-only admin client. The profile is removed by its foreign key. Native clients never receive an admin key. With an authenticated Supabase CLI linked to your project:

   ```sh
   npx supabase functions deploy delete-account --remote=YOUR_PROJECT_REF --no-verify-jwt --use-api
   ```

   The function performs its own token validation because publishable-key projects may use newer JWT signing keys. Alternatively deploy the same function in the Supabase dashboard. Built-in server environment variables supply the URL and service-role key. The app reports a clear error and keeps the session if deletion is not deployed or fails.

5. Rebuild with `./tool/native android` and install the update, or use `./tool/native ios` / `ios-device`. The account configuration is baked into the artifact and changing `.env` requires rebuilding. Open **Account and address** on Rooms, or **Settings → Account & address**. Create an account, verify your email, log in and save your country/address.

## What location changes

- Discover selects the saved country, displays the city/postal code and filters out other countries' products. An unsupported catalog country shows an honest empty state; you can browse India/US manually without changing your saved address.
- New rooms inherit the saved country and postal code when supported. Existing rooms keep their own region, currency, budget and postal code. Choosing a different region does not reinterpret old prices or overwrite room history.
- Only country and postal code are sent to the optional personal processor's `/api/recommendations` and existing offer lookups. Street address/name remain in the private account profile and encrypted local session cache; they are not sent to sellers or AI.
- The bundled catalog currently covers India and the United States. Without regional seller data, recommendations are country-based and delivery remains unconfirmed. No street-level, distance or delivery guarantee is inferred from the address.
- An operator's authorized offer feed can add exact `postalCodes` coverage to an exact-product offer. Matching valid offers lead the recommendation order. Wrong SKUs/country/currency, untrusted seller hosts and unavailable offers cannot earn a coverage recommendation. Checkout availability, shipping and taxes still need seller confirmation.

## Storage and recovery

Passwords are used only for the current Auth request and are not saved by Dwellio. Android encrypts the session and cached address with an Android Keystore key; iOS uses a device-only Keychain item. Session refresh is persisted before the profile fetch, signout clears local credentials, and changing Supabase project origin clears the old session. Project backups exclude account tokens and the full account profile. A room’s own shopping country/postal code remains part of its brief. Supabase manages password hashes and email delivery. Use **Forgot password?** for emailed recovery codes.

Delete account removes the online identity and address, with password confirmation. Local rooms remain accessible on this device and need manual export before uninstalling. Supabase access JWTs can remain valid until expiry after deletion, but the profile's foreign key and row policies prevent the deleted user from reading or recreating a profile.

## Verification

`server.test_recommendations` checks country and postcode ranking, wrong/unavailable feed rejection, unsupported regions and credential-free local fallback. Native core tests check profile/postal validation and safe defaults. Android device tests exercise signup → email code → address save → secure cache → logout, token refresh, recovery and password-confirmed account deletion with a local mock Auth server.

`cd supabase/tests && npm ci && npm test` runs 13 isolation/deletion checks against an isolated PostgreSQL engine (PGlite), including another user's read/update/delete/upsert attempts and deleted-user profile recreation. It does not connect to your Supabase project. Real email delivery, hosted project policies and the deployed delete function still require the project's public settings and setup steps above.

`python3 supabase/tests/verify-hosted.py --run` uses the signed-in CLI and the `.env` project to create two temporary, confirmed `example.invalid` accounts without sending email. It checks live password login, address save/readback, isolation in both directions, forbidden writes/deletes/upserts, session refresh, password-confirmed deletion, cascading profile deletion and logout. Admin credentials/passwords remain in memory; all temporary accounts and profiles are removed afterwards. This is an explicit cloud test, not part of the offline test suites. Twenty live checks passed on November 26; it does not verify signup email delivery or OTP recovery.

For Edge Function checks without cloud credentials: `npx --yes deno test supabase/functions/delete-account/handler_test.ts`. Type-check the deployed entrypoint with `npx --yes deno check --node-modules-dir=auto --no-lock supabase/functions/delete-account/index.ts`. The native helper uses a Simulator-only ad hoc identity for iOS Keychain access; real devices still need your Apple signing team.
