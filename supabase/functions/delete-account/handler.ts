type AuthReply = { data: { user: { id: string; email?: string } | null }; error: unknown };
type Client = { auth: { getUser(token: string): Promise<AuthReply>; signInWithPassword(value: { email: string; password: string }): Promise<AuthReply>; admin: { deleteUser(id: string): Promise<{ error: unknown }> } } };
export function accountDeletionHandler(makeClient: (url: string, key: string) => Client, config: { url: string; adminKey: string }) {
  return async (request: Request): Promise<Response> => {
    const headers = { "Content-Type": "application/json", "Cache-Control": "no-store" };
    const reply = (status: number, error: string) => new Response(JSON.stringify({ error }), { status, headers });
    if (request.method !== "POST") return reply(405, "Use POST.");
    const authorization = request.headers.get("Authorization") ?? "";
    if (!authorization.startsWith("Bearer ") || authorization.length > 10000) return reply(401, "Sign in again.");
    if (!config.url || !config.adminKey) return reply(503, "Account deletion is not configured.");
    try {
      const reader = request.body?.getReader();
      if (!reader) return reply(422, "Enter your current password.");
      const parts: Uint8Array[] = []; let size = 0;
      while (true) { const next = await reader.read(); if (next.done) break; size += next.value.length; if (size > 4096) { await reader.cancel(); return reply(413, "Request too large."); } parts.push(next.value); }
      const bytes = new Uint8Array(size); let offset = 0; for (const part of parts) { bytes.set(part, offset); offset += part.length; }
      const password = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes)).password;
      if (typeof password !== "string" || password.length < 1 || password.length > 128) return reply(422, "Enter your password to delete this account.");
      const admin = makeClient(config.url, config.adminKey);
      const identity = await admin.auth.getUser(authorization.slice(7));
      const user = identity.data.user;
      if (identity.error || !user?.email) return reply(401, "Sign in again.");
      // Never let reauthentication replace the admin client's authorization session.
      const check = makeClient(config.url, config.adminKey);
      const verified = await check.auth.signInWithPassword({ email: user.email, password });
      if (verified.error || verified.data.user?.id !== user.id) return reply(401, "Check your password and try again.");
      const deleted = await admin.auth.admin.deleteUser(user.id);
      if (deleted.error) return reply(503, "Account deletion could not finish. Try again later.");
      return new Response(JSON.stringify({ deleted: true }), { headers });
    } catch { return reply(400, "Could not process account deletion."); }
  };
}
