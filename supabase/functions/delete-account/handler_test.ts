import { accountDeletionHandler } from "./handler.ts";
function assert(value: unknown) { if (!value) throw new Error("Account deletion assertion failed"); }
function setup(options: { invalidJWT?: boolean; wrongUser?: boolean; adminError?: boolean } = {}) {
  const deleted: string[] = []; let clients = 0;
  const handler = accountDeletionHandler(() => { clients++; return { auth: {
    getUser: async () => ({ data: { user: options.invalidJWT ? null : { id: "own-id", email: "resident@example.com" } }, error: options.invalidJWT }),
    signInWithPassword: async ({password}: {password: string}) => ({ data: { user: { id: options.wrongUser ? "other-id" : "own-id", email: "resident@example.com" } }, error: password !== "correct-password" }),
    admin: { deleteUser: async (id: string) => { deleted.push(id); return { error: options.adminError }; } },
  } }; }, { url: "https://example.supabase.co", adminKey: "server-only-secret" });
  return { handler, deleted, clients: () => clients };
}
function request(body: unknown = {password:"correct-password"}, token = "Bearer user-jwt") { return new Request("https://example.supabase.co/functions/v1/delete-account", { method: "POST", headers: {Authorization:token}, body:JSON.stringify(body) }); }
Deno.test("requires POST and a user token", async () => { const s=setup();assert((await s.handler(new Request("https://example.com"))).status===405);assert((await s.handler(request({},""))).status===401);assert(s.clients()===0); });
Deno.test("invalid JWT cannot delete any account", async () => { const s=setup({invalidJWT:true});assert((await s.handler(request())).status===401);assert(s.deleted.length===0); });
Deno.test("wrong password cannot delete any account", async () => { const s=setup();assert((await s.handler(request({password:"wrong-password"}))).status===401);assert(s.deleted.length===0); });
Deno.test("reauthenticated identity must match the original user", async () => { const s=setup({wrongUser:true});assert((await s.handler(request())).status===401);assert(s.deleted.length===0); });
Deno.test("deletes only the authenticated user with a separate admin client", async () => { const s=setup();const result=await s.handler(request({password:"correct-password",id:"victim-id"}));assert(result.status===200);assert(s.deleted[0]==="own-id");assert(s.clients()===2);assert((await result.json()).deleted===true);assert(result.headers.get("Cache-Control")==="no-store"); });
Deno.test("oversized request is rejected before account access", async () => { const s=setup();assert((await s.handler(request({password:"x".repeat(5000)}))).status===413);assert(s.clients()===0); });
Deno.test("admin failure is surfaced without claiming deletion", async () => { const s=setup({adminError:true});assert((await s.handler(request())).status===503); });
Deno.test("missing password is rejected", async () => { const s=setup();assert((await s.handler(request({}))).status===422);assert(s.clients()===0); });
