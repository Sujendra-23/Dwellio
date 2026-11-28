import type { Json } from "./core.ts";
export interface Ledger {
  rpc(name: string, body?: unknown): Promise<any>;
  get(id: string, owner: string, image?: boolean): Promise<Json | undefined>;
  update(id: string, owner: string, values: Json): Promise<any>;
  closeVoice(id: string, owner: string): Promise<any>;
}
export class Store {
  constructor(private origin: string, private key: string) {}
  async request(
    path: string,
    method = "GET",
    body?: unknown,
    prefer?: string,
  ): Promise<any> {
    const headers: Record<string, string> = {
      apikey: this.key,
      Authorization: "Bearer " + this.key,
      "Content-Type": "application/json",
    };
    if (prefer) headers.Prefer = prefer;
    const result = await fetch(this.origin + "/rest/v1/" + path, {
      method,
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
      redirect: "error",
      signal: AbortSignal.timeout(12000),
    });
    if (!result.ok) {
      throw new Error("The processing ledger is unavailable. Try again later.");
    }
    return result.status === 204 ? null : await result.json();
  }
  rpc(name: string, body: unknown = {}) {
    return this.request("rpc/" + name, "POST", body);
  }
  async get(
    id: string,
    owner: string,
    image = false,
  ): Promise<Json | undefined> {
    const columns = "id,status,error,notes,created_at" +
      (image ? ",result_base64" : "");
    const rows = await this.request(
      "ai_processing_jobs?id=eq." + id + "&owner_hash=eq." + owner +
        "&select=" + columns + "&limit=1",
    );
    return rows[0];
  }
  update(id: string, owner: string, values: Json) {
    return this.request(
      "ai_processing_jobs?id=eq." + id + "&owner_hash=eq." + owner +
        "&status=eq.RUNNING",
      "PATCH",
      values,
      "return=minimal",
    );
  }
  closeVoice(id: string, owner: string) {
    return this.request(
      "ai_voice_sessions?id=eq." + id + "&owner_hash=eq." + owner,
      "PATCH",
      { closed_at: new Date().toISOString() },
      "return=minimal",
    );
  }
}
