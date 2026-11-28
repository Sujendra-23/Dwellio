import {
  brief,
  check,
  decode64,
  type Json,
  MAX_PHOTO,
  sha256,
  UUID,
} from "./core.ts";
import { photo } from "./images.ts";
import { render, type Settings } from "./preview.ts";
import { type Background, realtime } from "./realtime.ts";
import type { Ledger } from "./store.ts";
import { offers } from "./offers.ts";

const HEADERS = {
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
};
function json(value: unknown, status = 200) {
  return new Response(JSON.stringify(value), {
    status,
    headers: { ...HEADERS, "Content-Type": "application/json" },
  });
}
export async function boundedBody(
  request: Request,
  max: number,
): Promise<Uint8Array> {
  const reader = request.body?.getReader();
  check(reader, "A request body is required.");
  let count = 0;
  const parts: Uint8Array[] = [];
  while (true) {
    const next = await reader.read();
    if (next.done) break;
    count += next.value.length;
    if (count > max) {
      await reader.cancel();
      throw new Error("Request too large.");
    }
    parts.push(next.value);
  }
  const result = new Uint8Array(count);
  let at = 0;
  for (const part of parts) {
    result.set(part, at);
    at += part.length;
  }
  return result;
}
export function makeHandler(
  settings: Settings,
  store: Ledger,
  catalog: Json[],
  runtime: Background,
) {
  return async (request: Request): Promise<Response> => {
    const url = new URL(request.url), at = url.pathname.indexOf("/api/");
    const path = at >= 0
      ? url.pathname.slice(at)
      : url.pathname.endsWith("/health")
      ? "/health"
      : "/";
    const ready = Boolean(settings.key && settings.code.length >= 24);
    if (request.method === "GET" && path === "/health") {
      return json({
        status: ready ? "ready" : "configuration_required",
        aiConfigured: ready,
        projectStorage: "device_only",
        temporaryRetentionSeconds: 1800,
        hosting: "supabase_edge",
        voiceSessionSeconds: 120,
      });
    }
    if (request.method === "GET" && path === "/api/recommendations") {
      const country = url.searchParams.get("country") ?? "",
        postal = url.searchParams.get("postal") ?? "";
      if (!/^[A-Z]{2}$/.test(country) || postal.length > 20) {
        return json({ detail: "Choose a country and postal code." }, 422);
      }
      return json({
        country,
        postalCode: postal,
        items: catalog.filter((p) => p.country === country).map((p) => ({
          productId: p.id,
          reason: "Country catalog; seller delivery needs confirmation.",
          deliveryStatus: "unconfirmed",
        })),
      });
    }
    const offerMatch = /^\/api\/offers\/([A-Za-z0-9_-]{1,80})$/.exec(path);
    if (request.method === "GET" && offerMatch) {
      const country = url.searchParams.get("country") ?? "IN",
        postal = url.searchParams.get("postal") ?? "";
      if (!["IN", "US"].includes(country) || postal.length > 20) {
        return json(
          { detail: "Choose a supported country and postal code." },
          422,
        );
      }
      const p = catalog.find((p) =>
        p.id === offerMatch[1] && p.country === country
      );
      if (!p) return json({ detail: "Catalog product not found." }, 404);
      return json(await offers(p, catalog, settings.refreshPrices !== false));
    }
    if (!settings.code || settings.code.length < 24) {
      return json({ detail: "The AI service needs configuration." }, 503);
    }
    const auth = request.headers.get("Authorization") ?? "";
    if (!auth.startsWith("Bearer ") || auth.length > 512) {
      return json({ detail: "Check the service access code." }, 401);
    }
    const owner = await sha256(auth.slice(7)),
      expected = await sha256(settings.code);
    let difference = 0;
    for (let i = 0; i < expected.length; i++) {
      difference |= owner.charCodeAt(i) ^ expected.charCodeAt(i);
    }
    if (difference) {
      return json({ detail: "Check the service access code." }, 401);
    }
    if (request.method === "GET" && path === "/api/session") {
      return json({
        authorized: true,
        aiConfigured: ready,
        hosting: "supabase_edge",
        voiceSessionSeconds: 120,
      });
    }
    if (!ready) {
      return json({ detail: "The AI service needs its provider key." }, 503);
    }
    if (path === "/api/realtime") {
      if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
        return json({ detail: "Open a conversation WebSocket." }, 426);
      }
      return realtime(request, owner, settings, store, catalog, runtime);
    }
    try {
      if (request.method === "POST" && path === "/api/generate") {
        const bytes = await boundedBody(request, MAX_PHOTO + 128 * 1024);
        const form = await new Response(bytes.slice().buffer, {
          headers: {
            "Content-Type": request.headers.get("Content-Type") ?? "",
          },
        }).formData();
        const payload = form.get("payload"),
          id = form.get("idempotencyKey"),
          file = form.get("image");
        check(
          typeof payload === "string" &&
            new TextEncoder().encode(payload).length <= 65536,
        );
        check(typeof id === "string" && UUID.test(id));
        const b = brief(JSON.parse(payload));
        check(
          b.version.id.toLowerCase() === id.toLowerCase(),
          "The preview ID must match the design version.",
        );
        check(file instanceof File, "Choose a room photo.");
        const input = photo(new Uint8Array(await file.arrayBuffer()));
        const prefix = new TextEncoder().encode(JSON.stringify(b) + "\u0000"),
          digestBytes = new Uint8Array(prefix.length + input.bytes.length);
        digestBytes.set(prefix);
        digestBytes.set(input.bytes, prefix.length);
        const claim = await store.rpc("ai_claim_preview", {
          job_id: id,
          owner,
          request_digest: await sha256(digestBytes),
          daily_limit: settings.dailyImages,
        });
        const errors: Record<string, [number, string]> = {
          not_found: [404, "Preview request not found."],
          conflict: [
            409,
            "This preview ID already contains a different design.",
          ],
          quota: [429, "Daily preview limit reached. Try again tomorrow."],
          busy: [429, "The preview service is busy. Try again later."],
        };
        if (claim.error) {
          const [status, message] = errors[claim.error] ??
            [503, "Preview service is unavailable."];
          return json({ detail: message }, status);
        }
        if (claim.start) {
          runtime.waitUntil(render(id, owner, b, input, settings, store));
        }
        return json({ id, status: claim.status }, 202);
      }
      const match = /^\/api\/generate\/([0-9a-f-]{36})(\/image)?$/i.exec(path);
      if (request.method === "GET" && match && UUID.test(match[1])) {
        const id = match[1];
        let job = await store.get(id, owner, Boolean(match[2]));
        if (!job) return json({ detail: "Preview request not found." }, 404);
        const age = Date.now() - Date.parse(job.created_at);
        if (job.status === "RUNNING" && age > 150000) {
          await store.update(id, owner, {
            status: "FAILED",
            error:
              "The cloud preview did not finish. Check provider usage before a new request.",
          });
          job = { ...job, status: "FAILED" };
        }
        if (age > 1800000) {
          job = {
            ...job,
            status: "FAILED",
            result_base64: null,
            notes: null,
            error:
              "The temporary result expired. Your previous design remains on the phone.",
          };
        }
        if (match[2]) {
          if (job.status !== "COMPLETED" || !job.result_base64) {
            return json({ detail: "The preview is not available." }, 409);
          }
          return new Response(decode64(job.result_base64).slice().buffer, {
            headers: { ...HEADERS, "Content-Type": "image/jpeg" },
          });
        }
        return json({
          id,
          status: job.status,
          error: job.error,
          notes: job.notes,
        });
      }
      return json({ detail: "Endpoint not found." }, 404);
    } catch (error) {
      const message = error instanceof Error ? error.message : "";
      const known = [
        "Request too large.",
        "Choose a photo smaller than 15 MB.",
        "Choose an image up to 20 megapixels.",
        "Choose a still room photo.",
        "Use a valid JPEG, PNG or WebP room photo.",
        "The preview ID must match the design version.",
        "Choose a room photo.",
      ];
      return json({
        detail: known.includes(message)
          ? message
          : "The request could not finish. Check the room details, photo and service connection.",
      }, message === "Request too large." ? 413 : 422);
    }
  };
}
