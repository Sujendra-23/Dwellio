// User JWT and current password are checked by the handler. Server credentials
// never reach a mobile client. Deploy this function with --no-verify-jwt.
import { createClient } from "npm:@supabase/supabase-js@2.119.2";
import { accountDeletionHandler } from "./handler.ts";
Deno.serve(accountDeletionHandler(
  (url, key) => createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } }),
  { url: Deno.env.get("SUPABASE_URL") ?? "", adminKey: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "" },
));
